// Needs an empty MySQL database made from restropro_saas.sql (never a live one):
//   TEST_DATABASE_URL=mysql://user:pass@localhost:3306/restropro_test \
//   node --test --test-force-exit tests/bill_payment.test.js
const test = require("node:test");
const assert = require("node:assert");

const url = process.env.TEST_DATABASE_URL;
if (!url) {
  test("bill payment (skipped: set TEST_DATABASE_URL)", { skip: true }, () => {});
} else {
  process.env.DATABASE_URL = url;
  process.env.CREDENTIAL_ENCRYPTION_KEY = "0".repeat(64);
  const db = require("../src/config/mysql.db");
  const orders = require("../src/services/orders.service");
  const ordersController = require("../src/controllers/orders.controller");
  const posController = require("../src/controllers/pos.controller");

  let tenantId;
  let cashId;
  let itemId;
  const q = async (sql, params) => {
    const conn = await db.getMySqlPromiseConnection();
    try {
      return (await conn.query(sql, params))[0];
    } finally {
      conn.release();
    }
  };

  const newOrder = async (price = 10) => {
    const o = await q(`INSERT INTO orders (tenant_id, delivery_type, customer_type, token_no, status, payment_status) VALUES (?, 'dinein', 'WALKIN', 1, 'created', 'pending')`, [tenantId]);
    await q(`INSERT INTO order_items (order_id, item_id, price, quantity, status, tenant_id) VALUES (?, ?, ?, 2, 'created', ?)`, [o.insertId, itemId, price, tenantId]);
    return o.insertId;
  };
  const invoiceCount = async () => (await q(`SELECT COUNT(*) AS n FROM invoices WHERE tenant_id = ?`, [tenantId]))[0].n;

  const call = async (handler, body, username = "boss") => {
    const out = {};
    const res = { status: (s) => ((out.status = s), res), json: (b) => ((out.body = b), res) };
    const req = { body, params: {}, headers: {}, user: { tenant_id: tenantId, username }, app: { get: () => null }, __: (k) => k };
    await handler(req, res);
    return out;
  };
  const pay = (orderIds, clientPaymentId) =>
    call(ordersController.payAndCompleteKitchenOrder, {
      orderIds, subTotal: 20, taxTotal: 0, serviceChargeTotal: 0, total: 20,
      selectedPaymentType: cashId, payments: [{ paymentTypeId: cashId, amount: 20 }], clientPaymentId,
    });

  test.before(async () => {
    await db.schemaReady;
    tenantId = (await q(`INSERT INTO tenants (name, is_active) VALUES ('Test', 1)`)).insertId;
    await q(`INSERT INTO store_details (tenant_id, store_name, currency) VALUES (?, 'Test', 'USD')`, [tenantId]);
    await q(`INSERT INTO users (username, password, name, role, scope, tenant_id) VALUES ('boss', 'x', 'Boss', 'admin', '', ?), ('cashier', 'x', 'Cashier', 'user', 'POS,ORDERS', ?)`, [tenantId, tenantId]);
    cashId = (await q(`INSERT INTO payment_types (title, is_active, is_cash, tenant_id) VALUES ('Cash', 1, 1, ?)`, [tenantId])).insertId;
    itemId = (await q(`INSERT INTO menu_items (title, price, tenant_id) VALUES ('Lok Lak', 10, ?)`, [tenantId])).insertId;
  });

  test("the same payment sent again gets the first invoice back", async () => {
    const id = await newOrder();
    const first = await pay([id], "pay-1");
    assert.strictEqual(first.status, 200, JSON.stringify(first.body));
    const n = await invoiceCount();
    const again = await pay([id], "pay-1");
    assert.strictEqual(again.status, 200);
    assert.strictEqual(again.body.duplicate, true);
    assert.strictEqual(again.body.invoiceNo, first.body.invoiceNo);
    assert.strictEqual(await invoiceCount(), n);
  });

  test("a paid bill refuses a different payment", async () => {
    const id = await newOrder();
    const first = await pay([id], "pay-2");
    const n = await invoiceCount();
    for (const key of ["pay-3", undefined]) {
      const r = await pay([id], key);
      assert.strictEqual(r.status, 409);
      assert.strictEqual(r.body.code, "ORDER_ALREADY_PAID");
      assert.strictEqual(r.body.invoiceNo, first.body.invoiceNo);
    }
    assert.strictEqual(await invoiceCount(), n);
  });

  test("ten taps at the same moment make one invoice", async () => {
    const id = await newOrder();
    const n = await invoiceCount();
    const results = await Promise.all(Array.from({ length: 10 }, (_, i) => pay([id], i % 2 ? "pay-4" : `other-${i}`)));
    assert.strictEqual(await invoiceCount(), n + 1);
    assert.ok(results.some((r) => r.status === 200));
    assert.ok(results.every((r) => r.status === 200 || r.body.code === "ORDER_ALREADY_PAID"), JSON.stringify(results));
    const ledger = await q(`SELECT COUNT(*) AS n FROM register_payments WHERE tenant_id = ? AND order_id = ?`, [tenantId, id]);
    assert.strictEqual(ledger[0].n, 1);
  });

  test("ids that are not whole numbers never reach the database", async () => {
    for (const bad of [["1 OR 1=1"], ["x"], [1.5], [-1]]) {
      assert.strictEqual((await pay(bad, "bad")).status, 400);
      assert.strictEqual((await call(ordersController.cancelKitchenOrder, { orderIds: bad, reasonCode: "QUALITY" })).status, 400);
    }
  });

  test("cancelling needs a reason and a manager, and is recorded", async () => {
    const id = await newOrder();
    const cancel = (body, user) => call(ordersController.cancelKitchenOrder, { orderIds: [id], ...body }, user);
    assert.strictEqual((await cancel({})).status, 400);
    assert.strictEqual((await cancel({ reasonCode: "OTHER" })).status, 400);
    const refused = await cancel({ reasonCode: "DUPLICATE" }, "cashier");
    assert.strictEqual(refused.status, 403);
    assert.strictEqual(refused.body.code, "MANAGER_PIN_REQUIRED");
    assert.strictEqual((await q(`SELECT status FROM orders WHERE id = ?`, [id]))[0].status, "created");

    assert.strictEqual((await cancel({ reasonCode: "DUPLICATE", note: "twice" })).status, 200);
    assert.strictEqual((await q(`SELECT status FROM orders WHERE id = ?`, [id]))[0].status, "cancelled");
    const rows = await q(`SELECT * FROM pos_line_adjustments WHERE tenant_id = ? AND order_id = ?`, [tenantId, id]);
    assert.strictEqual(rows.length, 1);
    assert.strictEqual(rows[0].action, "void");
    assert.strictEqual(rows[0].reason_code, "DUPLICATE");
    assert.strictEqual(rows[0].performed_by, "boss");
    assert.strictEqual(rows[0].approved_by, "boss");
    assert.strictEqual(Number(rows[0].amount), 20);

    // Cancelling again records nothing new, and the order can no longer be paid.
    await cancel({ reasonCode: "DUPLICATE" });
    assert.strictEqual((await q(`SELECT COUNT(*) AS n FROM pos_line_adjustments WHERE order_id = ?`, [id]))[0].n, 1);
    assert.strictEqual((await pay([id], "pay-5")).body.code, "ORDER_CANCELLED");
  });

  test("a new sale sent several times at once is billed once", async () => {
    const n = await invoiceCount();
    const body = {
      clientOrderId: "sale-1", deliveryType: "takeaway", customerType: "WALKIN",
      cart: [{ id: itemId, title: "Lok Lak", price: 10, quantity: 2, recipeItems: [], addons_ids: [] }],
      netTotal: 20, taxTotal: 0, serviceChargeTotal: 0, total: 20, selectedPaymentType: cashId, payments: [{ paymentTypeId: cashId, amount: 20 }],
    };
    const results = await Promise.all(Array.from({ length: 4 }, () => call(posController.createOrderAndInvoice, body)));
    assert.ok(results.every((r) => r.status === 200 || r.status === 503), JSON.stringify(results));
    const last = await call(posController.createOrderAndInvoice, body);
    assert.strictEqual(last.status, 200, JSON.stringify(last.body));
    assert.strictEqual(await invoiceCount(), n + 1);
    assert.strictEqual((await q(`SELECT COUNT(*) AS n FROM orders WHERE tenant_id = ? AND client_order_id = 'sale-1'`, [tenantId]))[0].n, 1);
  });

  test("a sale whose order was not saved is finished without a second invoice", async () => {
    const invoiceId = await orders.createInvoiceDB(20, 0, 0, 20, "2026-01-01 10:00:00", cashId, tenantId, "boss", null, 0, null, null, 0, 0, null, null, null, null, 0, { payments: null, clientPaymentId: "sale-2" });
    const n = await invoiceCount();
    const r = await call(posController.createOrderAndInvoice, {
      clientOrderId: "sale-2", deliveryType: "takeaway", customerType: "WALKIN",
      cart: [{ id: itemId, title: "Lok Lak", price: 10, quantity: 2, recipeItems: [], addons_ids: [] }],
      netTotal: 20, taxTotal: 0, serviceChargeTotal: 0, total: 20, selectedPaymentType: cashId,
    });
    assert.strictEqual(r.status, 200, JSON.stringify(r.body));
    assert.strictEqual(r.body.invoiceId, invoiceId);
    assert.strictEqual(await invoiceCount(), n);
  });
}
