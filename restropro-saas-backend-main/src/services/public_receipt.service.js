const crypto = require("crypto");
const { getMySqlPromiseConnection } = require("../config/mysql.db");

function generatePublicToken() {
  return crypto.randomBytes(16).toString("hex");
}

/**
 * Ensures a completed invoice has a unique unguessable `public_token`.
 * Strictly scoped by tenant_id.
 */
exports.getOrCreateInvoicePublicTokenDB = async (invoiceId, tenantId) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [rows] = await conn.query(
      `SELECT id, public_token FROM invoices WHERE id = ? AND tenant_id = ? LIMIT 1`,
      [invoiceId, tenantId]
    );

    if (!rows.length) {
      return null;
    }

    if (rows[0].public_token) {
      return rows[0].public_token;
    }

    const token = generatePublicToken();
    await conn.query(
      `UPDATE invoices SET public_token = ? WHERE id = ? AND tenant_id = ? AND public_token IS NULL`,
      [token, invoiceId, tenantId]
    );

    const [updated] = await conn.query(
      `SELECT public_token FROM invoices WHERE id = ? AND tenant_id = ? LIMIT 1`,
      [invoiceId, tenantId]
    );

    return updated[0]?.public_token || token;
  } finally {
    conn.release();
  }
};

/**
 * Public read-only receipt lookup strictly by opaque `public_token`.
 * Returns ONLY customer-safe receipt details (no private customer phone/email or store secrets).
 */
exports.getPublicReceiptByTokenDB = async (token) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [invRows] = await conn.query(
      `SELECT
        i.id,
        i.tenant_id,
        i.created_at,
        i.sub_total,
        i.tax_total,
        i.service_charge_total,
        i.discount_total,
        i.promotion_discount_total,
        i.customer_group_discount_total,
        i.customer_group_name,
        i.total,
        i.status,
        i.refunded_total,
        i.balance_due,
        i.payment_type_id,
        pt.title AS payment_type
      FROM invoices i
      LEFT JOIN payment_types pt
        ON pt.id = i.payment_type_id AND pt.tenant_id = i.tenant_id
      WHERE i.public_token = ?
      LIMIT 1`,
      [token]
    );

    if (!invRows.length) {
      return null;
    }

    const invoice = invRows[0];
    const tenantId = invoice.tenant_id;

    // Fetch public store branding
    const [storeRows] = await conn.query(
      `SELECT
        store_name AS storeName,
        address,
        phone,
        currency,
        store_image AS storeImage,
        exchange_rate_usd_to_khr AS exchangeRateUsdToKhr
      FROM store_details
      WHERE tenant_id = ?
      LIMIT 1`,
      [tenantId]
    );

    // Fetch print header/footer
    const [printRows] = await conn.query(
      `SELECT
        header,
        footer,
        show_store_details AS showStoreDetails
      FROM print_settings
      WHERE tenant_id = ?
      LIMIT 1`,
      [tenantId]
    );

    // Fetch linked orders
    const [orders] = await conn.query(
      `SELECT
        o.id,
        o.token_no,
        o.delivery_type,
        o.payment_status,
        o.date,
        st.table_title,
        c.name AS customer_name
      FROM orders o
      LEFT JOIN store_tables st
        ON st.id = o.table_id AND st.tenant_id = o.tenant_id
      LEFT JOIN customers c
        ON c.phone = o.customer_id AND c.tenant_id = o.tenant_id
      WHERE o.invoice_id = ? AND o.tenant_id = ?
      ORDER BY o.id ASC`,
      [invoice.id, tenantId]
    );

    const orderIds = orders.map((o) => o.id);
    let items = [];

    if (orderIds.length > 0) {
      const [orderItems] = await conn.query(
        `SELECT
          oi.id,
          oi.order_id,
          oi.quantity,
          oi.price,
          oi.notes,
          oi.status,
          oi.addons,
          mi.title AS item_title,
          miv.title AS variant_title
        FROM order_items oi
        LEFT JOIN menu_items mi
          ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
        LEFT JOIN menu_item_variants miv
          ON miv.id = oi.variant_id AND miv.tenant_id = oi.tenant_id
        WHERE oi.order_id IN (?) AND oi.tenant_id = ? AND oi.status != 'cancelled'
        ORDER BY oi.id ASC`,
        [orderIds, tenantId]
      );

      // Parse addon JSON ids if stored, resolving titles safely
      const addonIdSet = new Set();
      orderItems.forEach((it) => {
        try {
          const parsed = typeof it.addons === "string" ? JSON.parse(it.addons) : it.addons;
          if (Array.isArray(parsed)) {
            parsed.forEach((a) => {
              const id = typeof a === "object" && a !== null ? a.id : a;
              if (id) addonIdSet.add(Number(id));
            });
          }
        } catch {
          // ignore malformed json
        }
      });

      const addonMap = new Map();
      if (addonIdSet.size > 0) {
        const [addonRows] = await conn.query(
          `SELECT id, title, price FROM menu_item_addons WHERE id IN (?) AND tenant_id = ?`,
          [Array.from(addonIdSet), tenantId]
        );
        addonRows.forEach((a) => addonMap.set(Number(a.id), a));
      }

      items = orderItems.map((it) => {
        let resolvedAddons = [];
        try {
          const parsed = typeof it.addons === "string" ? JSON.parse(it.addons) : it.addons;
          if (Array.isArray(parsed)) {
            resolvedAddons = parsed
              .map((a) => {
                if (typeof a === "object" && a !== null && a.title) {
                  return { title: a.title, price: Number(a.price || 0) };
                }
                const found = addonMap.get(Number(a));
                return found ? { title: found.title, price: Number(found.price || 0) } : null;
              })
              .filter(Boolean);
          }
        } catch {
          resolvedAddons = [];
        }

        return {
          id: it.id,
          title: it.item_title || "Item",
          variantTitle: it.variant_title || null,
          quantity: Number(it.quantity || 1),
          price: Number(it.price || 0),
          notes: it.notes || null,
          addons: resolvedAddons,
        };
      });
    }

    const totalItemsCount = items.reduce((sum, it) => sum + Number(it.quantity || 0), 0);
    const firstOrder = orders[0] || {};

    return {
      invoice: {
        id: invoice.id,
        createdAt: invoice.created_at,
        status: invoice.status || "PAID",
        paymentStatus: firstOrder.payment_status || "paid",
        paymentType: invoice.payment_type || "Cash",
        subTotal: Number(invoice.sub_total || 0),
        taxTotal: Number(invoice.tax_total || 0),
        serviceChargeTotal: Number(invoice.service_charge_total || 0),
        discountTotal: Number(invoice.discount_total || 0),
        promotionDiscountTotal: Number(invoice.promotion_discount_total || 0),
        customerGroupDiscountTotal: Number(invoice.customer_group_discount_total || 0),
        customerGroupName: invoice.customer_group_name || null,
        total: Number(invoice.total || 0),
        tipAmount: 0,
        refundedTotal: Number(invoice.refunded_total || 0),
        balanceDue: Number(invoice.balance_due || 0),
        totalItemsCount,
        customerName: firstOrder.customer_name || "Walk-in Guest",
        deliveryType: firstOrder.delivery_type || "dinein",
        tableTitle: firstOrder.table_title || null,
        tokens: orders.map((o) => o.token_no).filter(Boolean).join(", "),
      },
      store: storeRows[0] || {
        storeName: "POS AllKh",
        address: "",
        phone: "",
        currency: "$",
        storeImage: null,
        exchangeRateUsdToKhr: 4100,
      },
      printSettings: {
        header: printRows[0]?.header || "",
        footer: printRows[0]?.footer || "",
        showStoreDetails: printRows[0]?.showStoreDetails !== 0,
      },
      items,
    };
  } finally {
    conn.release();
  }
};
