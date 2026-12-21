/**
 * Ensures `public_token` column exists on `invoices` for public QR receipt links.
 * Idempotent: safe to run on every server startup.
 */
exports.ensurePublicReceiptSchema = async (pool) => {
  try {
    const conn = await pool.getConnection();
    try {
      const [columns] = await conn.query(`
        SELECT COLUMN_NAME
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE()
          AND TABLE_NAME = 'invoices'
          AND COLUMN_NAME = 'public_token'
      `);

      if (columns.length === 0) {
        await conn.query(`
          ALTER TABLE invoices
            ADD COLUMN public_token VARCHAR(64) NULL DEFAULT NULL,
            ADD UNIQUE INDEX idx_invoices_public_token (public_token)
        `);
        console.log("[Migration] Added public_token column to invoices");
      }
    } finally {
      conn.release();
    }
  } catch (err) {
    console.error("[Migration] ensurePublicReceiptSchema error:", err.message);
  }
};
