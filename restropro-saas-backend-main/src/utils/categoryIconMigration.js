/**
 * Migration: categories.icon (emoji shown on menu category tiles) and
 * categories.image (uploaded picture, takes precedence over the emoji).
 * Idempotent: checks INFORMATION_SCHEMA before adding.
 */
const { addColumnIfMissing } = require("./posFeaturesMigration");

exports.ensureCategoryIconSchema = async (pool) => {
  const conn = await pool.getConnection();
  try {
    await addColumnIfMissing(conn, "categories", "icon", "VARCHAR(32) NULL DEFAULT NULL");
    await addColumnIfMissing(conn, "categories", "image", "VARCHAR(500) NULL DEFAULT NULL");
  } finally {
    conn.release();
  }
};
