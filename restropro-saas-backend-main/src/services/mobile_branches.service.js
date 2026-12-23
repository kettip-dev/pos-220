/**
 * Branches of one business, as the customer app sees them.
 *
 * A branch is a tenant; branches of the same business share
 * `tenants.business_group_id`. Customer sessions stay bound to one tenant: a
 * customer who verified their phone at one branch gets a separate token for
 * each other branch of the same business, never for an unrelated restaurant.
 */
const { getMySqlPromiseConnection } = require("../config/mysql.db");
const { getOnlineOrderingSettingsDB, evaluateStoreAvailability } = require("./online_ordering.service");

/** The branch itself plus active branches of the same business that take online orders. */
exports.getMobileBranchesDB = async (tenantId) => {
  const conn = await getMySqlPromiseConnection();
  let rows;
  try {
    [rows] = await conn.query(
      `SELECT t.id, t.is_main_branch, sd.store_name, sd.address, sd.phone, sd.store_image,
              COALESCE(sd.unique_qr_code, sd.unique_id, CAST(t.id AS CHAR)) AS store_code
       FROM tenants me
       JOIN tenants t ON t.id = me.id
         OR (me.business_group_id IS NOT NULL AND t.business_group_id = me.business_group_id AND t.is_active = 1)
       JOIN store_details sd ON sd.tenant_id = t.id
       LEFT JOIN store_online_ordering_settings s ON s.tenant_id = t.id
       WHERE me.id = ? AND (t.id = me.id OR s.is_enabled = 1)
       ORDER BY t.is_main_branch DESC, sd.store_name ASC`,
      [tenantId]
    );
  } finally {
    conn.release();
  }

  return Promise.all(
    rows.map(async (row) => {
      const settings = await getOnlineOrderingSettingsDB(row.id);
      const { isOpenNow, canOrderAsap, canSchedule, isPaused, closedMessage } = evaluateStoreAvailability(settings);
      return {
        tenant_id: Number(row.id),
        store_code: row.store_code,
        name: row.store_name || "Restaurant",
        address: row.address || "",
        phone: row.phone || "",
        image: settings.brand_banner_url || row.store_image || null,
        is_main_branch: Boolean(row.is_main_branch),
        store_lat: settings.store_lat,
        store_lng: settings.store_lng,
        pickup_enabled: settings.pickup_enabled,
        delivery_enabled: settings.delivery_enabled,
        prep_time_minutes: settings.prep_time_minutes,
        max_delivery_radius_km: settings.max_delivery_radius_km,
        operating_hours: settings.operating_hours,
        isOpenNow,
        isPaused,
        canOrderAsap,
        canSchedule,
        closedMessage,
      };
    })
  );
};

/** True when both tenants are the same one, or branches of the same business. */
exports.areSiblingBranchesDB = async (tenantA, tenantB) => {
  if (Number(tenantA) === Number(tenantB)) return true;
  const conn = await getMySqlPromiseConnection();
  try {
    const [rows] = await conn.query(
      `SELECT 1
       FROM tenants a
       JOIN tenants b ON b.business_group_id = a.business_group_id
       WHERE a.id = ? AND b.id = ? AND a.business_group_id IS NOT NULL AND b.is_active = 1
       LIMIT 1`,
      [tenantA, tenantB]
    );
    return rows.length > 0;
  } finally {
    conn.release();
  }
};
