/**
 * Discounts and loyalty points on customer app orders, and the invoice that
 * records the sale once the order is handed over.
 *
 * Points spent on an app order are taken from the balance when the order is
 * placed, so they cannot be spent twice, and given back if it is cancelled or
 * declined.
 */
const { getMySqlPromiseConnection } = require("../config/mysql.db");
const {
  evaluateCartPromotions,
  calculateCustomerGroupDiscount,
  combineCartDiscounts,
} = require("../utils/promotionEvaluator");
const { getTenantLoyaltySettingsDB, pointsForDiscount } = require("./loyalty.service");
const { incrementRedemptions } = require("./promotions.service");
const { createInvoiceDB, completeOrdersAndSaveInvoiceIdDB } = require("./orders.service");

const round2 = (n) => Math.round((Number(n) + Number.EPSILON) * 100) / 100;

/** An unpaid KHQR order gives its points back after this long. */
const UNPAID_HOLD_MINUTES = 30;

/** Date whose local fields read as the time in Cambodia, whatever the server's time zone. */
const cambodiaClock = () => {
  const t = new Date(Date.now() + 7 * 60 * 60 * 1000);
  return new Date(
    t.getUTCFullYear(), t.getUTCMonth(), t.getUTCDate(), t.getUTCHours(), t.getUTCMinutes(), t.getUTCSeconds()
  );
};
exports.cambodiaClock = cambodiaClock;

const activePromotions = async (conn, tenantId) =>
  (await conn.query(`SELECT * FROM promotions WHERE tenant_id = ? AND is_active = 1`, [tenantId]))[0];

const diningOption = (fulfillmentType) => (fulfillmentType === "delivery" ? "delivery" : "takeaway");

/** Automatic offers running now, for the app's home page. Codes are never listed: some are private. */
exports.getMobileOffersDB = async (tenantId) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const promotions = (await activePromotions(conn, tenantId)).filter((p) => p.is_automatic && !p.promo_code);
    const now = cambodiaClock();
    const running = new Map();
    for (const option of ["takeaway", "delivery"]) {
      for (const p of evaluateCartPromotions({ promotions, diningOption: option, now }).eligiblePromotions) {
        running.set(p.id, { id: p.id, title: p.title, description: p.description || null });
      }
    }
    return [...running.values()];
  } finally {
    conn.release();
  }
};

/**
 * Promotion and customer group discounts for priced cart lines, by the same
 * rules as the POS.
 */
exports.calculateDiscountsTx = async (conn, tenantId, { lines, fulfillmentType, promoCode = null, customerPhone = null }) => {
  const code = String(promoCode || "").trim().toUpperCase().slice(0, 50) || null;
  const cartItems = lines.map((l) => ({
    id: l.item_id,
    title: l.item_title,
    price: l.unit_price,
    quantity: l.quantity,
    category_id: l.category_id,
  }));

  const [groupRows] = customerPhone
    ? await conn.query(
        `SELECT g.* FROM customers c
         JOIN customer_groups g ON g.id = c.customer_group_id AND g.tenant_id = c.tenant_id AND g.is_active = 1
         WHERE c.tenant_id = ? AND c.phone = ? LIMIT 1`,
        [tenantId, customerPhone]
      )
    : [[]];
  const group = groupRows[0] || null;

  const promotions = await activePromotions(conn, tenantId);
  const evaluated = evaluateCartPromotions({
    promotions,
    cartItems,
    diningOption: diningOption(fulfillmentType),
    enteredCode: code,
    customerGroupId: group?.id || null,
    now: cambodiaClock(),
  });
  const combined = combineCartDiscounts({
    groupDiscount: calculateCustomerGroupDiscount({ customerGroup: group, cartItems }).discountTotal,
    promoDiscount: evaluated.totalPromotionDiscount,
    appliedPromotions: evaluated.appliedPromotions,
  });

  // Discounts never exceed the food itself.
  const subtotal = round2(lines.reduce((sum, l) => sum + l.line_total, 0));
  const promo = Math.min(round2(combined.promoDiscountApplied), subtotal);
  const groupDiscount = Math.min(round2(combined.groupDiscountApplied), round2(subtotal - promo));

  let codeProblem = null;
  if (code && !combined.appliedPromotions.some((p) => String(p.promo_code || "").toUpperCase() === code)) {
    const sameCode = (p) => String(p.promo_code || "").trim().toUpperCase() === code;
    const promotion = promotions.find(sameCode);
    const min = Number(promotion?.min_order_amount || 0);
    if (!promotion) codeProblem = { reason: "invalid" };
    else if (!evaluated.eligiblePromotions.some(sameCode)) codeProblem = { reason: "not_now" };
    else if (evaluated.rawSubtotal < min) codeProblem = { reason: "min_order", min_order_amount: min };
    else codeProblem = { reason: "no_saving" };
  }

  return {
    promo_code: code && !codeProblem ? code : null,
    promo_code_problem: codeProblem,
    applied_promotions: combined.appliedPromotions,
    promotion_discount: promo,
    customer_group_id: groupDiscount > 0 ? group.id : null,
    customer_group_name: groupDiscount > 0 ? group.name || group.title || null : null,
    group_discount: groupDiscount,
  };
};

/** Points the customer has, can spend on this bill, and will earn from it. */
exports.calculatePointsDB = async (tenantId, { customerPhone, payable, redeem }) => {
  const settings = await getTenantLoyaltySettingsDB(tenantId);
  if (!settings.is_enabled) return null;
  let balance = 0;
  if (customerPhone) {
    await exports.releaseUnpaidHoldsDB(tenantId, customerPhone);
    const conn = await getMySqlPromiseConnection();
    try {
      const [rows] = await conn.query(
        `SELECT points_balance FROM customers WHERE tenant_id = ? AND phone = ? LIMIT 1`,
        [tenantId, customerPhone]
      );
      balance = Number(rows[0]?.points_balance || 0);
    } finally {
      conn.release();
    }
  }
  const best = pointsForDiscount(settings, { balance, requested: balance, payable });
  const used = redeem ? best : { points: 0, discount: 0 };
  return {
    balance,
    min_points: settings.min_points_to_redeem,
    can_use_points: best.points,
    can_use_discount: best.discount,
    points_used: used.points,
    discount: used.discount,
    points_to_earn: Math.floor(round2(payable - used.discount) * settings.points_per_dollar_spent),
  };
};

const movePointsTx = async (conn, tenantId, phone, delta, notes) => {
  const [rows] = await conn.query(
    `SELECT points_balance FROM customers WHERE tenant_id = ? AND phone = ? LIMIT 1 FOR UPDATE`,
    [tenantId, phone]
  );
  const balance = Number(rows[0]?.points_balance || 0) + delta;
  if (!rows.length || balance < 0) return false;
  await conn.query(`UPDATE customers SET points_balance = ? WHERE tenant_id = ? AND phone = ?`, [balance, tenantId, phone]);
  await conn.query(
    `INSERT INTO customer_loyalty_transactions
      (tenant_id, customer_phone, transaction_type, points, balance_after, notes)
     VALUES (?, ?, ?, ?, ?, ?)`,
    [tenantId, phone, delta < 0 ? "REDEEMED" : "VOID_REVERSAL", delta, balance, notes]
  );
  return true;
};

/** Take the points for an order that is being placed. Fails when they were spent meanwhile. */
exports.holdPointsTx = async (conn, tenantId, { phone, points, orderNumber }) => {
  if (!(points > 0)) return;
  if (!(await movePointsTx(conn, tenantId, phone, -points, `Used on app order ${orderNumber}`))) {
    const err = new Error("Your points have changed. Please check your order again.");
    err.statusCode = 409;
    throw err;
  }
};

/** Give an order's points back, once. */
exports.releasePointsDB = async (tenantId, onlineOrderId) => {
  const conn = await getMySqlPromiseConnection();
  try {
    await conn.beginTransaction();
    const [rows] = await conn.query(
      `SELECT order_number, customer_phone, points_redeemed FROM online_orders
       WHERE id = ? AND tenant_id = ? AND points_held = 1 AND invoice_id IS NULL FOR UPDATE`,
      [onlineOrderId, tenantId]
    );
    const order = rows[0];
    if (order) {
      await movePointsTx(conn, tenantId, order.customer_phone, Number(order.points_redeemed), `Returned from app order ${order.order_number}`);
      await conn.query(`UPDATE online_orders SET points_held = 0 WHERE id = ? AND tenant_id = ?`, [onlineOrderId, tenantId]);
    }
    await conn.commit();
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};

/** Points tied up in KHQR orders that were never paid. */
exports.releaseUnpaidHoldsDB = async (tenantId, customerPhone) => {
  const conn = await getMySqlPromiseConnection();
  let orders;
  try {
    [orders] = await conn.query(
      `SELECT id FROM online_orders
       WHERE tenant_id = ? AND customer_phone = ? AND status = 'pending_payment' AND points_held = 1
         AND created_at < NOW() - INTERVAL ? MINUTE`,
      [tenantId, customerPhone, UNPAID_HOLD_MINUTES]
    );
  } finally {
    conn.release();
  }
  for (const o of orders) await exports.releasePointsDB(tenantId, o.id);
};

/** A late payment arrived after the points were given back: take what is still there. */
exports.retakePointsAfterLatePaymentDB = async (tenantId, onlineOrderId) => {
  const conn = await getMySqlPromiseConnection();
  try {
    await conn.beginTransaction();
    const [rows] = await conn.query(
      `SELECT order_number, customer_phone, points_redeemed FROM online_orders
       WHERE id = ? AND tenant_id = ? AND points_redeemed > 0 AND points_held = 0 FOR UPDATE`,
      [onlineOrderId, tenantId]
    );
    const order = rows[0];
    if (order && (await movePointsTx(conn, tenantId, order.customer_phone, -Number(order.points_redeemed), `Used on app order ${order.order_number}`))) {
      await conn.query(`UPDATE online_orders SET points_held = 1 WHERE id = ? AND tenant_id = ?`, [onlineOrderId, tenantId]);
    }
    await conn.commit();
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};

/** The payment type the restaurant uses for this kind of money, or null. */
const findPaymentTypeId = async (conn, tenantId, paidOnline) => {
  const [types] = await conn.query(
    `SELECT id, title, is_cash FROM payment_types
     WHERE tenant_id = ? AND is_active = 1 AND is_room_charge = 0 AND is_gift_card = 0 ORDER BY id`,
    [tenantId]
  );
  const match = paidOnline
    ? types.find((t) => /khqr|aba|bakong/i.test(t.title)) || types.find((t) => /online|qr|bank/i.test(t.title))
    : types.find((t) => Number(t.is_cash) === 1) || types.find((t) => /cash/i.test(t.title));
  return match?.id || null;
};

/**
 * Create the invoice for a handed-over app order from the exact amounts the
 * customer agreed to, close its POS order, and post its loyalty points.
 * Safe to call twice. The delivery fee is stored as the service charge, the
 * only invoice column for a charge on top of the food.
 */
exports.settleOnlineOrderDB = async (tenantId, order, { session = null, username = null } = {}) => {
  if (!order.approved_order_id || order.invoice_id) return null;

  const conn = await getMySqlPromiseConnection();
  let paymentTypeId;
  try {
    // Claim it, so two taps cannot bill the order twice.
    const [claim] = await conn.query(
      `UPDATE online_orders oo JOIN orders o ON o.id = oo.approved_order_id AND o.tenant_id = oo.tenant_id
       SET oo.invoice_id = 0
       WHERE oo.id = ? AND oo.tenant_id = ? AND oo.invoice_id IS NULL AND o.invoice_id IS NULL AND o.status <> 'cancelled'`,
      [order.id, tenantId]
    );
    if (claim.affectedRows === 0) return null;
    paymentTypeId = await findPaymentTypeId(conn, tenantId, Boolean(order.payment_provider));
  } finally {
    conn.release();
  }

  let invoiceId;
  try {
    // Invoices list tax separately, also when it is already inside the price.
    const includedTax = round2(
      order.items
        .filter((i) => i.tax_type === "inclusive" && i.tax_rate > 0)
        .reduce((sum, i) => sum + i.line_total - (i.line_total * 100) / (100 + i.tax_rate), 0)
    );
    const promotions = order.applied_promotions || [];
    const now = new Date();
    const p2 = (n) => String(n).padStart(2, "0");
    const date = `${now.getFullYear()}-${p2(now.getMonth() + 1)}-${p2(now.getDate())} ${p2(now.getHours())}:${p2(now.getMinutes())}:${p2(now.getSeconds())}`;

    invoiceId = await createInvoiceDB(
      round2(order.subtotal - includedTax),
      round2(order.tax_total + includedTax),
      order.delivery_fee,
      order.grand_total,
      date,
      paymentTypeId,
      tenantId,
      username,
      null,
      0,
      null,
      promotions,
      order.promotion_discount,
      0,
      order.customer_phone,
      order.approved_order_id,
      order.customer_group_id,
      order.customer_group_name,
      order.group_discount,
      { session, reservedPoints: { points: order.points_redeemed, discount: order.points_discount } }
    );
  } catch (err) {
    const undo = await getMySqlPromiseConnection();
    try {
      await undo.query(`UPDATE online_orders SET invoice_id = NULL WHERE id = ? AND tenant_id = ? AND invoice_id = 0`, [order.id, tenantId]);
    } finally {
      undo.release();
    }
    throw err;
  }

  const done = await getMySqlPromiseConnection();
  try {
    await done.query(
      `UPDATE online_orders oo JOIN invoices i ON i.id = ? AND i.tenant_id = oo.tenant_id
       SET oo.invoice_id = i.id, oo.points_earned = i.loyalty_points_earned
       WHERE oo.id = ? AND oo.tenant_id = ?`,
      [invoiceId, order.id, tenantId]
    );
  } finally {
    done.release();
  }
  await completeOrdersAndSaveInvoiceIdDB(
    [order.approved_order_id], invoiceId, tenantId, order.customer_group_id, order.customer_group_name, order.group_discount
  );
  await incrementRedemptions(tenantId, (order.applied_promotions || []).map((p) => p.id));
  return invoiceId;
};

/** True when any of these POS orders came from the customer app and is not billed yet. */
exports.hasUnbilledAppOrderDB = async (tenantId, orderIds) => {
  const ids = (orderIds || []).map(Number).filter((n) => n > 0);
  if (!ids.length) return false;
  const conn = await getMySqlPromiseConnection();
  try {
    const [rows] = await conn.query(
      `SELECT id FROM orders WHERE tenant_id = ? AND id IN (?) AND online_order_id IS NOT NULL AND invoice_id IS NULL LIMIT 1`,
      [tenantId, ids]
    );
    return rows.length > 0;
  } finally {
    conn.release();
  }
};

/** One rating per finished order, shown with the restaurant's other feedback. */
exports.rateOnlineOrderDB = async (tenantId, onlineOrderId, customerPhone, { rating, comment }) => {
  const stars = Number(rating);
  if (!Number.isInteger(stars) || stars < 1 || stars > 5) {
    const err = new Error("Please choose 1 to 5 stars.");
    err.statusCode = 400;
    throw err;
  }
  const text = String(comment || "").trim().slice(0, 1000) || null;
  const conn = await getMySqlPromiseConnection();
  try {
    await conn.beginTransaction();
    const [res] = await conn.query(
      `UPDATE online_orders SET rating = ?, rating_comment = ?
       WHERE id = ? AND tenant_id = ? AND customer_phone = ? AND rating IS NULL AND status IN ('completed', 'delivered')`,
      [stars, text, Number(onlineOrderId), tenantId, customerPhone]
    );
    if (res.affectedRows === 0) {
      const err = new Error("This order cannot be rated.");
      err.statusCode = 409;
      throw err;
    }
    await conn.query(
      `INSERT INTO feedbacks (invoice_id, phone, average_rating, food_quality_rating, remarks, tenant_id)
       SELECT NULLIF(invoice_id, 0), customer_phone, ?, ?, ?, tenant_id FROM online_orders WHERE id = ? AND tenant_id = ?`,
      [stars, stars, text, Number(onlineOrderId), tenantId]
    );
    await conn.commit();
  } catch (err) {
    await conn.rollback();
    throw err;
  } finally {
    conn.release();
  }
};
