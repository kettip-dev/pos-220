/**
 * Migration: invoice activity trail.
 *
 * invoice_audit_log started as a VOID-only ENUM log. It now records every
 * after-the-fact action on an invoice (void, refund, pay later, due payment,
 * write-off, reprint), so:
 *  - `action` becomes VARCHAR(30): no more ENUM ALTERs each time an action is added.
 *  - `performed_by_name` keeps who did it even after the user is deleted
 *    (performed_by is a FK that goes NULL on user delete).
 *  - `approved_by`, `amount`, `register_id`, `session_id`, `details` add the
 *    manager override, money involved, the till it happened on, and extras.
 *  - reason / statuses become nullable: a reprint has neither.
 *  - Triggers make the log append-only. FK cascades (tenant/invoice delete,
 *    username rename) do not fire triggers in InnoDB, so those still work.
 *
 * Also adds staff_alert_settings.max_reprints for the reprint alert rule.
 *
 * Idempotent: every change checks INFORMATION_SCHEMA first.
 */
exports.ensureInvoiceActivitySchema = async (pool) => {
  const conn = await pool.getConnection();
  try {
    const columnInfo = async (table, column) => {
      const [rows] = await conn.query(
        `SELECT COLUMN_TYPE, IS_NULLABLE FROM INFORMATION_SCHEMA.COLUMNS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?`,
        [table, column]
      );
      return rows[0] || null;
    };
    const hasIndex = async (table, index) => {
      const [rows] = await conn.query(
        `SELECT 1 FROM INFORMATION_SCHEMA.STATISTICS
         WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND INDEX_NAME = ? LIMIT 1`,
        [table, index]
      );
      return rows.length > 0;
    };

    if (!(await columnInfo("invoice_audit_log", "id"))) return; // base table comes from the void migration

    const action = await columnInfo("invoice_audit_log", "action");
    if (action && action.COLUMN_TYPE.startsWith("enum(")) {
      await conn.query(`ALTER TABLE invoice_audit_log MODIFY COLUMN action VARCHAR(30) NOT NULL`);
      console.log("[Migration] invoice_audit_log.action is now VARCHAR(30)");
    }

    for (const col of ["reason", "previous_status", "new_status"]) {
      const info = await columnInfo("invoice_audit_log", col);
      if (info && info.IS_NULLABLE === "NO") {
        await conn.query(`ALTER TABLE invoice_audit_log MODIFY COLUMN ${col} ${info.COLUMN_TYPE} NULL`);
        console.log(`[Migration] invoice_audit_log.${col} is now nullable`);
      }
    }

    const newColumns = [
      ["performed_by_name", "VARCHAR(255) NULL AFTER performed_by"],
      ["approved_by", "VARCHAR(255) NULL AFTER performed_by_name"],
      ["amount", "DECIMAL(14, 2) NULL AFTER reason"],
      ["register_id", "INT NULL"],
      ["session_id", "INT NULL"],
      ["details", "JSON NULL"],
    ];
    for (const [name, spec] of newColumns) {
      if (!(await columnInfo("invoice_audit_log", name))) {
        await conn.query(`ALTER TABLE invoice_audit_log ADD COLUMN ${name} ${spec}`);
        console.log(`[Migration] Added invoice_audit_log.${name}`);
      }
    }

    if (!(await hasIndex("invoice_audit_log", "invoice_audit_log_tenant_action_idx"))) {
      await conn.query(
        `ALTER TABLE invoice_audit_log ADD KEY invoice_audit_log_tenant_action_idx (tenant_id, action, created_at)`
      );
    }

    // Older rows: snapshot the name while the user still exists.
    await conn.query(
      `UPDATE invoice_audit_log al
       JOIN users u ON u.username = al.performed_by AND u.tenant_id = al.tenant_id
       SET al.performed_by_name = u.name
       WHERE al.performed_by_name IS NULL`
    );

    // Append-only. Created after the backfill above, which is an UPDATE.
    const [triggers] = await conn.query(
      `SELECT TRIGGER_NAME FROM INFORMATION_SCHEMA.TRIGGERS
       WHERE TRIGGER_SCHEMA = DATABASE() AND EVENT_OBJECT_TABLE = 'invoice_audit_log'`
    );
    const existing = new Set(triggers.map((t) => t.TRIGGER_NAME));
    const lockTriggers = [
      ["invoice_audit_log_no_update", "UPDATE"],
      ["invoice_audit_log_no_delete", "DELETE"],
    ];
    for (const [name, event] of lockTriggers) {
      if (existing.has(name)) continue;
      try {
        await conn.query(
          `CREATE TRIGGER ${name} BEFORE ${event} ON invoice_audit_log FOR EACH ROW
           SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'invoice_audit_log is append-only'`
        );
        console.log(`[Migration] Added ${name} trigger`);
      } catch (error) {
        // Some hosted MySQL users lack TRIGGER rights; the app never edits the log anyway.
        // Typical cause: binary logging on without SUPER; set log_bin_trust_function_creators=1 to enable.
        console.log(`[Migration] Skipped ${name} trigger (${error.code || error.message})`);
      }
    }

    if ((await columnInfo("staff_alert_settings", "id")) && !(await columnInfo("staff_alert_settings", "max_reprints"))) {
      await conn.query(`ALTER TABLE staff_alert_settings ADD COLUMN max_reprints INT NOT NULL DEFAULT 3`);
      console.log("[Migration] Added staff_alert_settings.max_reprints");
    }
  } finally {
    conn.release();
  }
};
