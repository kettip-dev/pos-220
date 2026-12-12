const { getMySqlPromiseConnection } = require("../config/mysql.db");
const { tenantFilter } = require("../utils/tenant_scope");

const getDateRangeFilter = (type, from, to) => {
  const params = [];
  let filter = "";

  switch (type) {
    case "custom": {
      params.push(from, to);
      filter = `DATE(al.created_at) >= ? AND DATE(al.created_at) <= ?`;
      break;
    }
    case "today": {
      filter = `DATE(al.created_at) = CURDATE()`;
      break;
    }
    case "yesterday": {
      filter = `DATE(al.created_at) = DATE_SUB(CURDATE(), INTERVAL 1 DAY)`;
      break;
    }
    case "last_7days": {
      filter = `DATE(al.created_at) >= DATE_SUB(CURDATE(), INTERVAL 7 DAY) AND DATE(al.created_at) <= CURDATE()`;
      break;
    }
    case "this_month": {
      filter = `YEAR(al.created_at) = YEAR(NOW()) AND MONTH(al.created_at) = MONTH(NOW())`;
      break;
    }
    case "last_month": {
      filter = `DATE(al.created_at) >= DATE_SUB(CURDATE(), INTERVAL 1 MONTH) AND DATE(al.created_at) <= CURDATE()`;
      break;
    }
    default: {
      filter = "1 = 1";
    }
  }

  return { params, filter };
};

const SELECT_COLUMNS = `
  al.id,
  al.invoice_id,
  al.invoice_number,
  al.action,
  al.performed_by,
  COALESCE(al.performed_by_name, u.name) AS performed_by_name,
  al.approved_by,
  al.reason,
  al.amount,
  al.previous_status,
  al.new_status,
  al.created_at
`;

const businessColumn = (scope, alias = "al") =>
  scope?.mode === "all" ? `${alias}.tenant_id AS business_tenant_id,` : "";

exports.getInvoiceAuditLogsDB = async (scope, {
  page = 1,
  perPage = 10,
  invoiceNumber = "",
  performedBy = "",
  action = "",
  type = "",
  from = null,
  to = null,
} = {}) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const currentPage = Math.max(parseInt(page, 10) || 1, 1);
    const limit = Math.min(Math.max(parseInt(perPage, 10) || 10, 1), 100);
    const offset = (currentPage - 1) * limit;

    const { params: dateParams, filter: dateFilter } = getDateRangeFilter(type, from, to);
    const { sql: tenantSql, params: tenantParams } = tenantFilter(scope, "al");

    const conditions = [tenantSql, dateFilter];
    const params = [...tenantParams, ...dateParams];

    if (invoiceNumber) {
      conditions.push(`al.invoice_number LIKE ?`);
      params.push(`%${invoiceNumber}%`);
    }

    if (performedBy) {
      conditions.push(`(al.performed_by LIKE ? OR u.name LIKE ?)`);
      params.push(`%${performedBy}%`, `%${performedBy}%`);
    }

    if (action) {
      conditions.push(`al.action = ?`);
      params.push(action);
    }

    const whereClause = conditions.join(" AND ");

    const sql = `
      SELECT
        ${businessColumn(scope)}
        ${SELECT_COLUMNS}
      FROM invoice_audit_log al
      LEFT JOIN users u ON u.username = al.performed_by AND u.tenant_id = al.tenant_id
      WHERE ${whereClause}
      ORDER BY al.created_at DESC
      LIMIT ? OFFSET ?
    `;

    const countSql = `
      SELECT COUNT(*) AS total
      FROM invoice_audit_log al
      LEFT JOIN users u ON u.username = al.performed_by AND u.tenant_id = al.tenant_id
      WHERE ${whereClause}
    `;

    const [[auditLogs], [countResult]] = await Promise.all([
      conn.query(sql, [...params, limit, offset]),
      conn.query(countSql, params),
    ]);

    const totalAuditLogs = countResult[0].total;

    return {
      auditLogs,
      currentPage,
      perPage: limit,
      totalPages: Math.ceil(totalAuditLogs / limit),
      totalAuditLogs,
    };
  } catch (error) {
    console.error(error);
    throw error;
  } finally {
    conn.release();
  }
};

exports.getInvoiceAuditLogsForInvoiceDB = async (scope, invoiceId) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const { sql: tenantSql, params: tenantParams } = tenantFilter(scope, "al");

    const sql = `
      SELECT
        ${businessColumn(scope)}
        ${SELECT_COLUMNS}
      FROM invoice_audit_log al
      LEFT JOIN users u ON u.username = al.performed_by AND u.tenant_id = al.tenant_id
      WHERE ${tenantSql} AND al.invoice_id = ?
      ORDER BY al.created_at DESC
    `;

    const [auditLogs] = await conn.query(sql, [...tenantParams, invoiceId]);
    return auditLogs;
  } catch (error) {
    console.error(error);
    throw error;
  } finally {
    conn.release();
  }
};

/* -------------------------------------------------------------------------- */
/* Writing                                                                     */
/* -------------------------------------------------------------------------- */

/**
 * Append one row to the invoice activity trail, inside the caller's transaction.
 * The performer's display name is snapshotted from users so the row still says
 * who did it after that user is deleted.
 */
exports.logInvoiceActivityTx = async (conn, {
  tenantId,
  invoiceId,
  action,
  performedBy = null,
  approvedBy = null,
  reason = null,
  amount = null,
  previousStatus = null,
  newStatus = null,
  registerId = null,
  sessionId = null,
  details = null,
}) => {
  await conn.query(
    `INSERT INTO invoice_audit_log
     (tenant_id, invoice_id, invoice_number, action, performed_by, performed_by_name, approved_by,
      reason, amount, previous_status, new_status, register_id, session_id, details)
     VALUES (?, ?, ?, ?, ?,
       (SELECT u.name FROM users u WHERE u.username = ? AND u.tenant_id = ? LIMIT 1),
       ?, ?, ?, ?, ?, ?, ?, ?)`,
    [
      tenantId, invoiceId, invoiceId, action, performedBy,
      performedBy, tenantId,
      approvedBy,
      reason == null ? null : String(reason).slice(0, 500),
      amount == null ? null : Number(amount),
      previousStatus, newStatus, registerId, sessionId,
      details == null ? null : JSON.stringify(details),
    ]
  );
};

/** Own-connection wrapper for actions that are not part of a larger transaction (e.g. reprint). */
exports.logInvoiceActivityDB = async (entry) => {
  const conn = await getMySqlPromiseConnection();
  try {
    await exports.logInvoiceActivityTx(conn, entry);
  } finally {
    conn.release();
  }
};

/**
 * Record a receipt reprint. Returns the reprint number (1 = first reprint),
 * or null when the invoice does not belong to the tenant.
 */
exports.recordInvoiceReprintDB = async (tenantId, invoiceId, { username, session = null, source = "invoices" } = {}) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [[invoice]] = await conn.query(
      `SELECT id, status FROM invoices WHERE id = ? AND tenant_id = ? LIMIT 1`,
      [invoiceId, tenantId]
    );
    if (!invoice) return null;
    const [[{ n }]] = await conn.query(
      `SELECT COUNT(*) AS n FROM invoice_audit_log WHERE tenant_id = ? AND invoice_id = ? AND action = 'REPRINT'`,
      [tenantId, invoiceId]
    );
    const reprintNo = Number(n) + 1;
    await exports.logInvoiceActivityTx(conn, {
      tenantId,
      invoiceId: invoice.id,
      action: "REPRINT",
      performedBy: username,
      reason: `Receipt reprint #${reprintNo}${invoice.status === "VOID" ? " (invoice is voided)" : ""}`,
      previousStatus: invoice.status,
      newStatus: invoice.status,
      registerId: session?.register_id || null,
      sessionId: session?.id || null,
      details: { reprintNo, source: String(source || "").slice(0, 40) },
    });
    return reprintNo;
  } finally {
    conn.release();
  }
};

/* -------------------------------------------------------------------------- */
/* Timeline                                                                    */
/* -------------------------------------------------------------------------- */

const num = (v) => (v == null ? null : Math.round(Number(v) * 100) / 100);
const parseJson = (v) => {
  if (v == null || typeof v === "object") return v;
  try { return JSON.parse(v); } catch { return null; }
};

/**
 * Everything that happened to one invoice, oldest first, built from the tables
 * that already record it:
 *   orders                -> ORDER_OPENED (who rang it in)
 *   pos_line_adjustments  -> ITEM_COMP / ITEM_DISCOUNT / ITEM_VOID / ITEM_RESTORE
 *   invoices              -> CREATED
 *   register_payments     -> PAYMENT (one per tender line, incl. split-bill guests)
 *   invoice_refunds       -> REFUND (with approver)
 *   invoice_audit_log     -> VOID, PAY_LATER, DUE_PAYMENT, WRITE_OFF, REPRINT, ...
 * Returns null when the invoice is not in scope.
 */
exports.getInvoiceTimelineDB = async (scope, invoiceId) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const { sql: tenantSql, params: tenantParams } = tenantFilter(scope, "i");
    const [[invoice]] = await conn.query(
      `SELECT i.id, i.tenant_id, i.created_at, i.created_by, cu.name AS created_by_name, i.total, i.status,
              i.sub_total, i.discount_total, i.customer_phone, i.payment_type_id, pt.title AS payment_type_title,
              i.register_session_id, r.name AS register_name,
              i.voided_at, i.voided_by, i.void_reason
       FROM invoices i
       LEFT JOIN users cu ON cu.username = i.created_by AND cu.tenant_id = i.tenant_id
       LEFT JOIN payment_types pt ON pt.id = i.payment_type_id AND pt.tenant_id = i.tenant_id
       LEFT JOIN register_sessions rs ON rs.id = i.register_session_id AND rs.tenant_id = i.tenant_id
       LEFT JOIN registers r ON r.id = rs.register_id AND r.tenant_id = i.tenant_id
       WHERE ${tenantSql} AND i.id = ?
       LIMIT 1`,
      [...tenantParams, invoiceId]
    );
    if (!invoice) return null;

    const tenantId = invoice.tenant_id;
    const id = invoice.id;
    const userName = `(SELECT name FROM users WHERE username = %s AND tenant_id = ${Number(tenantId)} LIMIT 1)`;

    const [[orders], [adjustments], [payments], [refunds], [audit]] = await Promise.all([
      conn.query(
        `SELECT o.id, o.date, o.created_by, ${userName.replace("%s", "o.created_by")} AS created_by_name,
                o.token_no, o.delivery_type, o.table_id
         FROM orders o WHERE o.tenant_id = ? AND o.invoice_id = ?`,
        [tenantId, id]
      ),
      conn.query(
        `SELECT a.id, a.action, a.reason_code, a.note, a.order_id, a.item_title, a.quantity, a.amount,
                a.sent_to_kitchen, a.performed_by, ${userName.replace("%s", "a.performed_by")} AS performed_by_name,
                a.approved_by, a.created_at
         FROM pos_line_adjustments a
         WHERE a.tenant_id = ? AND a.order_id IN (SELECT id FROM orders WHERE tenant_id = ? AND invoice_id = ?)`,
        [tenantId, tenantId, id]
      ),
      conn.query(
        `SELECT p.id, p.source, p.sub_invoice_id, p.payment_type_title, p.is_cash, p.amount, p.tip_amount,
                p.tendered_primary, p.change_primary, p.reference, p.server_username,
                p.created_by, ${userName.replace("%s", "p.created_by")} AS created_by_name,
                p.created_at, r.name AS register_name, si.seat_label
         FROM register_payments p
         LEFT JOIN registers r ON r.id = p.register_id AND r.tenant_id = p.tenant_id
         LEFT JOIN order_sub_invoices si ON si.id = p.sub_invoice_id AND si.tenant_id = p.tenant_id
         WHERE p.tenant_id = ?
           AND (
             (p.invoice_id = ? AND p.source = 'SALE')
             OR (p.source = 'SUB_INVOICE' AND p.order_id IN (SELECT id FROM orders WHERE tenant_id = ? AND invoice_id = ?))
           )`,
        [tenantId, id, tenantId, id]
      ),
      conn.query(
        `SELECT f.id, f.refund_no, f.refund_type, f.amount, f.reason_code, f.reason, f.payment_type_title,
                f.items, f.created_by, ${userName.replace("%s", "f.created_by")} AS created_by_name,
                f.approved_by, f.created_at
         FROM invoice_refunds f WHERE f.tenant_id = ? AND f.invoice_id = ?`,
        [tenantId, id]
      ),
      conn.query(
        `SELECT al.id, al.action, al.performed_by,
                COALESCE(al.performed_by_name, u.name) AS performed_by_name,
                al.approved_by, al.reason, al.amount, al.previous_status, al.new_status,
                al.details, al.created_at, r.name AS register_name
         FROM invoice_audit_log al
         LEFT JOIN users u ON u.username = al.performed_by AND u.tenant_id = al.tenant_id
         LEFT JOIN registers r ON r.id = al.register_id AND r.tenant_id = al.tenant_id
         WHERE al.tenant_id = ? AND al.invoice_id = ?`,
        [tenantId, id]
      ),
    ]);

    const events = [];
    const push = (e) => events.push({ approvedBy: null, amount: null, register: null, details: null, ...e });

    orders.forEach((o) =>
      push({
        id: `order-${o.id}`,
        type: "ORDER_OPENED",
        at: o.date,
        by: o.created_by,
        byName: o.created_by_name,
        title: `Order #${o.id} opened`,
        description: [o.token_no ? `Token ${o.token_no}` : null, o.delivery_type || null].filter(Boolean).join(" · ") || null,
      })
    );

    adjustments.forEach((a) =>
      push({
        id: `adj-${a.id}`,
        type: `ITEM_${String(a.action).toUpperCase()}`,
        at: a.created_at,
        by: a.performed_by,
        byName: a.performed_by_name,
        approvedBy: a.approved_by,
        amount: num(a.amount),
        title: `Item ${a.action}: ${a.quantity} × ${a.item_title || "item"}`,
        description: [a.reason_code, a.note, a.sent_to_kitchen ? "after sending to kitchen" : null].filter(Boolean).join(" · ") || null,
      })
    );

    push({
      id: `created-${id}`,
      type: "CREATED",
      at: invoice.created_at,
      by: invoice.created_by,
      byName: invoice.created_by_name,
      amount: num(invoice.total),
      register: invoice.register_name,
      title: `Invoice #${id} created`,
      description: [
        Number(invoice.discount_total) > 0 ? `Discount ${num(invoice.discount_total)}` : null,
        invoice.customer_phone ? `Customer ${invoice.customer_phone}` : null,
      ].filter(Boolean).join(" · ") || null,
    });

    if (payments.length > 0) {
      payments.forEach((p) =>
        push({
          id: `pay-${p.id}`,
          type: "PAYMENT",
          at: p.created_at,
          by: p.created_by,
          byName: p.created_by_name,
          amount: num(p.amount),
          register: p.register_name,
          title: `Paid ${p.payment_type_title || ""}`.trim(),
          method: p.payment_type_title,
          description: [
            p.seat_label ? `Split bill: ${p.seat_label}` : null,
            Number(p.tip_amount) > 0 ? `Tip ${num(p.tip_amount)}` : null,
            p.is_cash && Number(p.tendered_primary) > 0 ? `Tendered ${num(p.tendered_primary)}, change ${num(p.change_primary)}` : null,
            p.reference ? `Ref ${p.reference}` : null,
            p.server_username && p.server_username !== p.created_by ? `Server ${p.server_username}` : null,
          ].filter(Boolean).join(" · ") || null,
        })
      );
    } else if (invoice.payment_type_title) {
      // Sales from before the register ledger existed: only the invoice knows how it was paid.
      push({
        id: `pay-legacy-${id}`,
        type: "PAYMENT",
        at: invoice.created_at,
        by: invoice.created_by,
        byName: invoice.created_by_name,
        amount: num(invoice.total),
        title: `Paid ${invoice.payment_type_title}`,
        method: invoice.payment_type_title,
        description: null,
      });
    }

    refunds.forEach((f) => {
      const items = parseJson(f.items);
      push({
        id: `refund-${f.id}`,
        type: "REFUND",
        at: f.created_at,
        by: f.created_by,
        byName: f.created_by_name,
        approvedBy: f.approved_by,
        amount: num(f.amount),
        title: `Refund #${f.refund_no} (${String(f.refund_type || "").toLowerCase()})`,
        description: [
          f.reason_code,
          f.reason,
          f.payment_type_title ? `Paid back by ${f.payment_type_title}` : null,
          Array.isArray(items) && items.length ? items.map((it) => `${it.quantity || 1} × ${it.title || it.item_title || "item"}`).join(", ") : null,
        ].filter(Boolean).join(" · ") || null,
      });
    });

    const hasRefundRows = refunds.length > 0;
    audit.forEach((al) => {
      // Refunds come from invoice_refunds (richer: approver, items); the audit copy would duplicate them.
      if (al.action === "REFUND" && hasRefundRows) return;
      push({
        id: `audit-${al.id}`,
        type: al.action,
        at: al.created_at,
        by: al.performed_by,
        byName: al.performed_by_name,
        approvedBy: al.approved_by,
        amount: num(al.amount),
        register: al.register_name,
        title: null,
        description: al.reason,
        statusChange: al.previous_status && al.new_status && al.previous_status !== al.new_status
          ? { from: al.previous_status, to: al.new_status }
          : null,
        details: parseJson(al.details),
      });
    });

    // Oldest first; same-second ties keep the natural order (order -> created -> paid).
    const rank = { ORDER_OPENED: 0, ITEM_COMP: 1, ITEM_DISCOUNT: 1, ITEM_VOID: 1, ITEM_RESTORE: 1, CREATED: 2, PAYMENT: 3 };
    events.sort((a, b) =>
      new Date(a.at) - new Date(b.at) || (rank[a.type] ?? 4) - (rank[b.type] ?? 4)
    );

    return {
      invoice: {
        id,
        status: invoice.status,
        total: num(invoice.total),
        createdAt: invoice.created_at,
        createdBy: invoice.created_by,
        createdByName: invoice.created_by_name,
        register: invoice.register_name,
        businessTenantId: scope?.mode === "all" ? tenantId : undefined,
      },
      events,
    };
  } finally {
    conn.release();
  }
};
