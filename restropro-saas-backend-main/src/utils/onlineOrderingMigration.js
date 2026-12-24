/**
 * Idempotent database schema migration for White-Label Mobile Online Ordering
 * (Pickup & Delivery, Customer OTP Auth, Addresses, Pluggable Payments).
 */

async function columnExists(conn, tableName, columnName) {
  const [rows] = await conn.query(
    `SELECT COLUMN_NAME
     FROM INFORMATION_SCHEMA.COLUMNS
     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?`,
    [tableName, columnName]
  );
  return rows.length > 0;
}

async function indexExists(conn, tableName, indexName) {
  const [rows] = await conn.query(
    `SELECT INDEX_NAME
     FROM INFORMATION_SCHEMA.STATISTICS
     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND INDEX_NAME = ?`,
    [tableName, indexName]
  );
  return rows.length > 0;
}

exports.ensureOnlineOrderingSchema = async (pool) => {
  const conn = await pool.getConnection();
  try {
    await conn.query(`
      CREATE TABLE IF NOT EXISTS store_online_ordering_settings (
        tenant_id INT NOT NULL PRIMARY KEY,
        is_enabled TINYINT(1) NOT NULL DEFAULT 0,
        is_paused TINYINT(1) NOT NULL DEFAULT 0,
        pause_reason VARCHAR(255) NULL,
        auto_accept_to_kitchen TINYINT(1) NOT NULL DEFAULT 0,
        pickup_enabled TINYINT(1) NOT NULL DEFAULT 1,
        delivery_enabled TINYINT(1) NOT NULL DEFAULT 1,
        prep_time_minutes INT NOT NULL DEFAULT 20,
        slot_interval_minutes INT NOT NULL DEFAULT 15,
        max_schedule_days INT NOT NULL DEFAULT 2,
        store_lat DECIMAL(10, 7) NULL,
        store_lng DECIMAL(10, 7) NULL,
        max_delivery_radius_km DECIMAL(6, 2) NOT NULL DEFAULT 10.00,
        min_order_amount DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
        delivery_fee_tiers_json JSON NULL,
        operating_hours_json JSON NULL,
        cod_enabled TINYINT(1) NOT NULL DEFAULT 1,
        online_payment_enabled TINYINT(1) NOT NULL DEFAULT 0,
        payment_provider VARCHAR(40) NOT NULL DEFAULT 'aba_payway',
        payment_sandbox TINYINT(1) NOT NULL DEFAULT 1,
        payment_credentials_enc TEXT NULL,
        brand_primary_color VARCHAR(20) NOT NULL DEFAULT '#E11D48',
        brand_banner_url VARCHAR(512) NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await conn.query(`
      CREATE TABLE IF NOT EXISTS customer_otp_codes (
        id BIGINT AUTO_INCREMENT PRIMARY KEY,
        tenant_id INT NOT NULL,
        phone VARCHAR(40) NOT NULL,
        code_hash VARCHAR(128) NOT NULL,
        attempts INT NOT NULL DEFAULT 0,
        expires_at DATETIME NOT NULL,
        consumed_at DATETIME NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        INDEX idx_customer_otp_lookup (tenant_id, phone, created_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await conn.query(`
      CREATE TABLE IF NOT EXISTS customer_devices (
        id BIGINT AUTO_INCREMENT PRIMARY KEY,
        tenant_id INT NOT NULL,
        customer_phone VARCHAR(40) NOT NULL,
        fcm_token VARCHAR(512) NOT NULL,
        platform VARCHAR(20) NOT NULL DEFAULT 'android',
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        UNIQUE KEY uniq_customer_device (tenant_id, customer_phone, fcm_token(191)),
        INDEX idx_customer_device_owner (tenant_id, customer_phone)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await conn.query(`
      CREATE TABLE IF NOT EXISTS customer_addresses (
        id BIGINT AUTO_INCREMENT PRIMARY KEY,
        tenant_id INT NOT NULL,
        customer_phone VARCHAR(40) NOT NULL,
        label VARCHAR(60) NOT NULL DEFAULT 'Home',
        address_text VARCHAR(500) NOT NULL,
        landmark_note VARCHAR(255) NULL,
        lat DECIMAL(10, 7) NOT NULL,
        lng DECIMAL(10, 7) NOT NULL,
        is_default TINYINT(1) NOT NULL DEFAULT 0,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        INDEX idx_customer_addresses_owner (tenant_id, customer_phone)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await conn.query(`
      CREATE TABLE IF NOT EXISTS online_orders (
        id BIGINT AUTO_INCREMENT PRIMARY KEY,
        tenant_id INT NOT NULL,
        order_number VARCHAR(32) NOT NULL,
        customer_phone VARCHAR(40) NOT NULL,
        customer_name VARCHAR(150) NULL,
        fulfillment_type ENUM('pickup', 'delivery') NOT NULL,
        schedule_type ENUM('asap', 'scheduled') NOT NULL DEFAULT 'asap',
        scheduled_for DATETIME NULL,
        status VARCHAR(32) NOT NULL DEFAULT 'pending_approval',
        eta_minutes INT NULL,
        driver_name VARCHAR(120) NULL,
        driver_phone VARCHAR(40) NULL,
        delivery_address_json JSON NULL,
        distance_km DECIMAL(8, 2) NULL,
        delivery_fee DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
        subtotal DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
        tax_total DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
        grand_total DECIMAL(10, 2) NOT NULL DEFAULT 0.00,
        notes VARCHAR(500) NULL,
        payment_method VARCHAR(32) NOT NULL DEFAULT 'cod',
        payment_status VARCHAR(24) NOT NULL DEFAULT 'unpaid',
        payment_provider VARCHAR(40) NULL,
        payment_provider_ref VARCHAR(128) NULL,
        payment_payload_json JSON NULL,
        paid_at DATETIME NULL,
        approved_order_id INT NULL,
        approved_by VARCHAR(120) NULL,
        approved_at DATETIME NULL,
        rejection_reason VARCHAR(255) NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
        updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
        UNIQUE KEY uniq_online_order_number (tenant_id, order_number),
        INDEX idx_online_orders_tenant_status (tenant_id, status, created_at),
        INDEX idx_online_orders_customer (tenant_id, customer_phone, created_at),
        INDEX idx_online_orders_provider_ref (payment_provider, payment_provider_ref),
        INDEX idx_online_orders_approved (tenant_id, approved_order_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    await conn.query(`
      CREATE TABLE IF NOT EXISTS online_order_items (
        id BIGINT AUTO_INCREMENT PRIMARY KEY,
        online_order_id BIGINT NOT NULL,
        tenant_id INT NOT NULL,
        item_id INT NOT NULL,
        item_title VARCHAR(255) NOT NULL,
        variant_id INT NULL,
        variant_title VARCHAR(150) NULL,
        unit_price DECIMAL(10, 2) NOT NULL,
        quantity INT NOT NULL DEFAULT 1,
        line_total DECIMAL(10, 2) NOT NULL,
        addons_json JSON NULL,
        notes VARCHAR(500) NULL,
        tax_rate DECIMAL(6, 2) NOT NULL DEFAULT 0.00,
        tax_type VARCHAR(20) NULL,
        INDEX idx_online_order_items_order (online_order_id, tenant_id)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
    `);

    if (!(await columnExists(conn, "customer_otp_codes", "provider_request_id"))) {
      await conn.query(`ALTER TABLE customer_otp_codes ADD COLUMN provider_request_id VARCHAR(64) NULL`);
    }
    const newColumns = [
      ["store_online_ordering_settings", "banners_json", "JSON NULL"],
      ["online_orders", "promo_code", "VARCHAR(50) NULL"],
      ["online_orders", "applied_promotions_json", "JSON NULL"],
      ["online_orders", "promotion_discount", "DECIMAL(10, 2) NOT NULL DEFAULT 0.00"],
      ["online_orders", "customer_group_id", "INT NULL"],
      ["online_orders", "customer_group_name", "VARCHAR(100) NULL"],
      ["online_orders", "group_discount", "DECIMAL(10, 2) NOT NULL DEFAULT 0.00"],
      ["online_orders", "points_redeemed", "INT NOT NULL DEFAULT 0"],
      ["online_orders", "points_discount", "DECIMAL(10, 2) NOT NULL DEFAULT 0.00"],
      ["online_orders", "points_held", "TINYINT(1) NOT NULL DEFAULT 0"],
      ["online_orders", "points_earned", "INT NOT NULL DEFAULT 0"],
      ["online_orders", "invoice_id", "INT NULL"],
      ["online_orders", "rating", "TINYINT NULL"],
      ["online_orders", "rating_comment", "VARCHAR(1000) NULL"],
      ["online_order_items", "combo_json", "JSON NULL"],
    ];
    for (const [table, column, definition] of newColumns) {
      if (!(await columnExists(conn, table, column))) {
        await conn.query(`ALTER TABLE ${table} ADD COLUMN ${column} ${definition}`);
      }
    }
    if (!(await columnExists(conn, "orders", "online_order_id"))) {
      await conn.query(`ALTER TABLE orders ADD COLUMN online_order_id BIGINT NULL`);
    }
    if (!(await indexExists(conn, "orders", "idx_orders_online_order_id"))) {
      await conn.query(`ALTER TABLE orders ADD INDEX idx_orders_online_order_id (tenant_id, online_order_id)`);
    }

    console.log("[Migration] Online ordering schema ready.");
  } finally {
    conn.release();
  }
};
