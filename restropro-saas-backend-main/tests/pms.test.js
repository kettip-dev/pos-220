const test = require("node:test");
const assert = require("node:assert");

// Mocking dependencies before importing service
const mockDb = {
  query: async () => [[]],
  release: () => {},
};

const mockPool = {
  getConnection: async () => mockDb,
};

// Store original fetch
const originalFetch = global.fetch;

test.beforeEach(() => {
  // Reset mocks
  mockDb.query = async () => [[]];
});

test.after(() => {
  global.fetch = originalFetch;
});

// We require mysql.db and override getConnection for testing
const mysqlModule = require("../src/config/mysql.db");
const originalGetConn = mysqlModule.getMySqlPromiseConnection;
mysqlModule.getMySqlPromiseConnection = async () => mockDb;

const pmsService = require("../src/services/pms.service");

// Only tender paid with a room-charge payment type is posted to the folio:
// answers the payment type and register_payments lookups for a bill whose
// room-charge part is `roomAmount` (in store currency).
const ROOM_CHARGE_TYPE_ID = 7;
function roomChargeTender(sql, roomAmount) {
  if (sql.includes("FROM payment_types") && sql.includes("is_room_charge")) {
    return [[{ id: ROOM_CHARGE_TYPE_ID }]];
  }
  if (sql.includes("FROM register_payments")) {
    return [[{ total: roomAmount }]];
  }
  return null;
}
const isOrderLookup = (sql) => /SELECT[\s\S]*FROM orders\s+WHERE id = \?/.test(sql);

test("getPmsSettingsDB returns default config when no row in database", async () => {
  mockDb.query = async (sql, params) => {
    assert.match(sql, /SELECT[\s\S]*FROM pms_settings/i);
    assert.strictEqual(params[0], 1);
    return [[]]; // No existing record
  };

  const settings = await pmsService.getPmsSettingsDB(1);
  assert.strictEqual(settings.tenant_id, 1);
  assert.strictEqual(settings.is_enabled, 0);
  // The backend runs in Docker, so a PMS on the same machine is the Docker host.
  assert.strictEqual(settings.pms_base_url, "http://host.docker.internal:8000");
  assert.strictEqual(settings.pms_property_id, null);
  assert.strictEqual(settings.pms_api_key, null);
  assert.strictEqual(settings.auto_post_on_settle, 1);
});

test("savePmsSettingsDB normalizes trailing slashes and ensures Charge to Room payment type", async () => {
  const executedQueries = [];
  mockDb.query = async (sql, params) => {
    executedQueries.push({ sql, params });
    if (sql.includes("SELECT id FROM payment_types")) {
      return [[]]; // payment type doesn't exist yet
    }
    if (sql.includes("SELECT tenant_id")) {
      return [[{
        tenant_id: 1,
        is_enabled: 1,
        pms_base_url: "http://localhost:8000",
        pms_property_id: "prop-uuid-123",
        pms_api_key: "secret-key",
        auto_post_on_settle: 1,
      }]];
    }
    return [[]];
  };

  const saved = await pmsService.savePmsSettingsDB(1, {
    is_enabled: 1,
    pms_base_url: "http://localhost:8000///",
    pms_property_id: "prop-uuid-123",
    pms_api_key: "secret-key",
  });

  // Check URL normalized without trailing slash
  const insertQuery = executedQueries.find((q) => q.sql.includes("INSERT INTO pms_settings"));
  assert.ok(insertQuery);
  assert.strictEqual(insertQuery.params[2], "http://localhost:8000");

  // Check "Charge to Room" payment type inserted
  const paymentInsert = executedQueries.find((q) => q.sql.includes("INSERT INTO payment_types"));
  assert.ok(paymentInsert);
  assert.strictEqual(paymentInsert.params[0], 1);

  assert.strictEqual(saved.is_enabled, 1);
  assert.strictEqual(saved.pms_property_id, "prop-uuid-123");
});

test("verifyRoomGuestDB returns disabled error when PMS is not enabled", async () => {
  mockDb.query = async () => [[]]; // Default disabled settings
  const result = await pmsService.verifyRoomGuestDB(1, "302");
  assert.strictEqual(result.valid, false);
  assert.strictEqual(result.error, "PMS_DISABLED");
});

test("verifyRoomGuestDB sends correct headers and query parameters to PMS", async () => {
  mockDb.query = async (sql) => {
    if (sql.includes("FROM pms_settings")) {
      return [[{
        tenant_id: 1,
        is_enabled: 1,
        pms_base_url: "http://localhost:8000",
        pms_property_id: "prop-999",
        pms_api_key: "my-pos-secret",
      }]];
    }
    return [[]];
  };

  let capturedUrl = "";
  let capturedHeaders = {};

  global.fetch = async (url, options) => {
    capturedUrl = url;
    capturedHeaders = options.headers;
    return {
      ok: true,
      text: async () => JSON.stringify({
        valid: true,
        room_number: "302",
        guest_name: "Sokha Seng",
        reservation_id: "res-uuid-123",
        can_post_charges: true,
      }),
    };
  };

  const verification = await pmsService.verifyRoomGuestDB(1, "302");
  assert.strictEqual(verification.valid, true);
  assert.strictEqual(verification.guest_name, "Sokha Seng");
  assert.strictEqual(capturedUrl, "http://localhost:8000/api/v1/integrations/pos/verify-room?room_number=302");
  assert.strictEqual(capturedHeaders["X-PMS-API-Key"], "my-pos-secret");
  assert.strictEqual(capturedHeaders["X-Property-ID"], "prop-999");
});

test("postRoomChargeForOrderDB correctly converts USD bill to integer cents and updates order", async () => {
  const executedUpdates = [];

  mockDb.query = async (sql, params) => {
    const tender = roomChargeTender(sql, 25.50);
    if (tender) return tender;
    if (isOrderLookup(sql)) {
      return [[{
        id: 1042,
        invoice_id: 501,
        status: "completed",
        pms_reservation_id: "res-uuid-123",
        pms_room_number: "302",
        pms_guest_name: "Sokha Seng",
        pms_charge_id: null,
        pms_sync_status: "PENDING",
      }]];
    }
    if (sql.includes("FROM store_details")) {
      return [[{ currency: "USD", exchange_rate_usd_to_khr: 4100 }]];
    }
    if (sql.includes("FROM pms_settings")) {
      return [[{
        tenant_id: 1,
        is_enabled: 1,
        pms_base_url: "http://localhost:8000",
        pms_property_id: "prop-999",
        pms_api_key: "secret",
      }]];
    }
    if (sql.includes("UPDATE orders")) {
      executedUpdates.push({ sql, params });
      return [{ affectedRows: 1 }];
    }
    return [[]];
  };

  let capturedBody = null;
  global.fetch = async (url, options) => {
    capturedBody = JSON.parse(options.body);
    return {
      ok: true,
      text: async () => JSON.stringify({
        charge_id: "charge-uuid-abc",
        status: "POSTED",
      }),
    };
  };

  const result = await pmsService.postRoomChargeForOrderDB(1, 1042, "Front Desk Cashier");

  assert.strictEqual(result.success, true);
  assert.strictEqual(result.charge_id, "charge-uuid-abc");
  assert.strictEqual(result.status, "SYNCED");
  assert.strictEqual(capturedBody.amount_usd_cents, 2550); // $25.50 -> 2550 cents
  assert.strictEqual(capturedBody.category, "ROOM_SERVICE");
  assert.strictEqual(capturedBody.reservation_id, "res-uuid-123");

  const orderUpdate = executedUpdates.find((u) => u.sql.includes("UPDATE orders"));
  assert.ok(orderUpdate);
  assert.strictEqual(orderUpdate.params[0], "charge-uuid-abc");
  assert.strictEqual(orderUpdate.params[1], 1042);
});

test("postRoomChargeForOrderDB converts KHR currency using exchange rate", async () => {
  mockDb.query = async (sql) => {
    const tender = roomChargeTender(sql, 102500); // 102,500 KHR @ 4100 = $25.00
    if (tender) return tender;
    if (isOrderLookup(sql)) {
      return [[{
        id: 1043,
        invoice_id: 502,
        status: "completed",
        pms_reservation_id: "res-uuid-khr",
        pms_room_number: "201",
        pms_charge_id: null,
        pms_sync_status: "NONE",
      }]];
    }
    if (sql.includes("FROM store_details")) {
      return [[{ currency: "KHR", exchange_rate_usd_to_khr: 4100 }]];
    }
    if (sql.includes("FROM pms_settings")) {
      return [[{
        tenant_id: 1,
        is_enabled: 1,
        pms_base_url: "http://localhost:8000",
        pms_property_id: "prop-999",
        pms_api_key: "secret",
      }]];
    }
    return [[]];
  };

  let capturedBody = null;
  global.fetch = async (url, options) => {
    capturedBody = JSON.parse(options.body);
    return {
      ok: true,
      text: async () => JSON.stringify({ charge_id: "charge-khr-1", status: "POSTED" }),
    };
  };

  const result = await pmsService.postRoomChargeForOrderDB(1, 1043);
  assert.strictEqual(result.success, true);
  assert.strictEqual(capturedBody.amount_usd_cents, 2500); // 102500 / 4100 * 100 = 2500
});

test("postRoomChargeForOrderDB falls back to pms_sync_queue when PMS is offline", async () => {
  const executedInserts = [];

  mockDb.query = async (sql, params) => {
    const tender = roomChargeTender(sql, 15.00);
    if (tender) return tender;
    if (isOrderLookup(sql)) {
      return [[{
        id: 1044,
        invoice_id: 503,
        status: "completed",
        pms_reservation_id: "res-uuid-offline",
        pms_room_number: "105",
        pms_charge_id: null,
        pms_sync_status: "NONE",
      }]];
    }
    if (sql.includes("FROM store_details")) {
      return [[{ currency: "USD", exchange_rate_usd_to_khr: 4100 }]];
    }
    if (sql.includes("FROM pms_settings")) {
      return [[{
        tenant_id: 1,
        is_enabled: 1,
        pms_base_url: "http://localhost:8000",
        pms_property_id: "prop-999",
        pms_api_key: "secret",
      }]];
    }
    if (sql.includes("INSERT INTO pms_sync_queue")) {
      executedInserts.push({ sql, params });
      return [{ insertId: 1 }];
    }
    return [[]];
  };

  // Simulate network crash / timeout
  global.fetch = async () => {
    const err = new Error("connect ECONNREFUSED 127.0.0.1:8000");
    err.code = "ECONNREFUSED";
    throw err;
  };

  const result = await pmsService.postRoomChargeForOrderDB(1, 1044);

  assert.strictEqual(result.success, true);
  assert.strictEqual(result.queued, true);
  assert.strictEqual(result.status, "PENDING");
  assert.match(result.message, /queued/i);

  const queueInsert = executedInserts.find((i) => i.sql.includes("INSERT INTO pms_sync_queue"));
  assert.ok(queueInsert);
  assert.strictEqual(queueInsert.params[0], 1); // tenant_id
  assert.strictEqual(queueInsert.params[1], 1044); // order_id
  assert.strictEqual(queueInsert.params[2], "POST_CHARGE");
  assert.strictEqual(queueInsert.params[3], JSON.stringify({
    reservation_id: "res-uuid-offline",
    pos_order_id: "1044",
    pos_order_number: "ORD-1044",
    category: "ROOM_SERVICE",
    description_en: "Room Service - Order #1044 (Room 105)",
    amount_usd_cents: 1500,
    posted_by_name: "POS AllKh",
  }));
});

test("voidRoomChargeForOrderDB voids charge and updates sync status", async () => {
  const executedUpdates = [];

  mockDb.query = async (sql, params) => {
    if (sql.includes("FROM orders WHERE id = ?")) {
      return [[{
        id: 1045,
        pms_reservation_id: "res-uuid-void",
        pms_charge_id: "charge-to-void-123",
        pms_sync_status: "SYNCED",
      }]];
    }
    if (sql.includes("FROM pms_settings")) {
      return [[{
        tenant_id: 1,
        is_enabled: 1,
        pms_base_url: "http://localhost:8000",
        pms_property_id: "prop-999",
        pms_api_key: "secret",
      }]];
    }
    if (sql.includes("UPDATE orders SET pms_sync_status = 'VOIDED'")) {
      executedUpdates.push({ sql, params });
      return [{ affectedRows: 1 }];
    }
    return [[]];
  };

  let capturedBody = null;
  global.fetch = async (url, options) => {
    capturedBody = JSON.parse(options.body);
    return {
      ok: true,
      text: async () => JSON.stringify({
        charge_id: "charge-to-void-123",
        is_void: true,
        status: "VOIDED",
      }),
    };
  };

  const result = await pmsService.voidRoomChargeForOrderDB(1, 1045, "Guest returned tray");

  assert.strictEqual(result.success, true);
  assert.strictEqual(result.is_void, true);
  assert.strictEqual(capturedBody.charge_id, "charge-to-void-123");
  assert.strictEqual(capturedBody.void_reason, "Guest returned tray");
  assert.ok(executedUpdates.some((u) => u.params[0] === 1045));
});

test("processSyncQueueDB retries pending items and updates status to COMPLETED", async () => {
  const executedUpdates = [];

  mockDb.query = async (sql, params) => {
    if (sql.includes("FROM pms_settings")) {
      return [[{
        tenant_id: 1,
        is_enabled: 1,
        pms_base_url: "http://localhost:8000",
        pms_property_id: "prop-999",
        pms_api_key: "secret",
      }]];
    }
    if (sql.includes("FROM pms_sync_queue")) {
      return [[{
        id: 99,
        tenant_id: 1,
        order_id: 1044,
        action: "POST_CHARGE",
        payload: JSON.stringify({
          reservation_id: "res-uuid-offline",
          pos_order_id: "1044",
          amount_usd_cents: 1500,
        }),
        attempts: 1,
        status: "PENDING",
      }]];
    }
    // Before resending, the worker checks the order is still open and unposted.
    if (isOrderLookup(sql)) {
      return [[{ status: "completed", pms_sync_status: "PENDING", pms_charge_id: null }]];
    }
    if (sql.includes("UPDATE pms_sync_queue") || sql.includes("UPDATE orders")) {
      executedUpdates.push({ sql, params });
      return [{ affectedRows: 1 }];
    }
    return [[]];
  };

  global.fetch = async () => ({
    ok: true,
    text: async () => JSON.stringify({
      charge_id: "recovered-charge-999",
      status: "POSTED",
    }),
  });

  const res = await pmsService.processSyncQueueDB(1);
  assert.strictEqual(res.total, 1);
  assert.strictEqual(res.processed, 1);

  // Check queue item updated to COMPLETED
  const queueUpdate = executedUpdates.find((u) => u.sql.includes("SET status = 'COMPLETED'"));
  assert.ok(queueUpdate);
  assert.strictEqual(queueUpdate.params[0], 99);

  // Check order updated to SYNCED
  const orderUpdate = executedUpdates.find((u) => u.sql.includes("pms_sync_status = 'SYNCED'"));
  assert.ok(orderUpdate);
  assert.strictEqual(orderUpdate.params[0], "recovered-charge-999");
  assert.strictEqual(orderUpdate.params[1], 1044);
});
