const { getMySqlPromiseConnection } = require("../config/mysql.db");
const { getCurrencyDB, getStoreSettingDB } = require("./settings.service");
const { tenantFilter } = require("../utils/tenant_scope");
const { nonVoidInvoiceFilter } = require("./invoice.service");
const { DEFAULT_STAFF_ALERT_SETTINGS, flagStaffActivity } = require("../utils/staffActivityRules");
const { computeMenuEngineering, loadMenuEngineeringData } = require("./menu_engineering.service");

const REPORT_TITLES = {
  "sales-summary": "Sales Summary",
  "gross-sales": "Gross Sales",
  "net-sales": "Net Sales",
  "sales-by-hour": "Sales by Hour",
  "sales-by-day": "Sales by Day",
  "sales-by-month": "Sales by Month",
  "sales-by-order-type": "Sales by Order Type",
  "sales-by-delivery-app": "Sales by Delivery App",
  "unusual-staff-activity": "Unusual Staff Activity",
  "profit-and-loss": "Profit & Loss",
  "menu-engineering": "Menu Engineering",
  "sales-by-table": "Sales by Table",
  "invoice-detail": "Invoice Detail",
  "voids-cancellations": "Voids & Cancellations",
  "average-order-value": "Average Order Value",
  "payment-summary": "Payment Summary",
  "cash-report": "Cash Report",
  "card-report": "Card Report",
  "unpaid-orders": "Unpaid Orders",
  "payment-type-mix": "Payment Type Mix",
  "top-selling-items": "Top Selling Items",
  "low-selling-items": "Low Selling Items",
  "item-sales": "Item Sales",
  "category-sales": "Category Sales",
  "variant-sales": "Variant Sales",
  "addon-sales": "Addon Sales",
  "menu-price-audit": "Menu Price Audit",
  "customer-summary": "Customer Summary",
  "new-customers": "New Customers",
  "returning-customers": "Returning Customers",
  "top-customers": "Top Customers",
  "customer-birthdays": "Customer Birthdays",
  "member-customers": "Member Customers",
  "order-status": "Order Status",
  "kitchen-performance": "Kitchen Performance",
  "token-report": "Token Report",
  "qr-order-report": "QR Order Report",
  "table-turnover": "Table Turnover",
  "staff-created-orders": "Staff Created Orders",
  "inventory-summary": "Inventory Summary",
  "low-stock": "Low Stock",
  "stock-movements": "Stock Movements",
  "wastage": "Wastage",
  "recipe-usage": "Recipe Usage",
  "stock-reorder": "Reorder List",
  "tax-summary": "Tax Summary",
  "tax-by-item": "Tax by Item",
  "service-charge": "Service Charge",
  "discount-summary": "Discount Summary",
  "daily-close": "Daily Close",
  "invoice-register": "Invoice Register",
  "reservation-summary": "Reservation Summary",
  "upcoming-reservations": "Upcoming Reservations",
  "reservation-no-show": "Reservation No-Show",
  "feedback-summary": "Feedback Summary",
  "negative-feedback": "Negative Feedback",
  "recommendation-score": "Recommendation Score",
  "register-sessions": "Register Sessions (Z Reports)",
  "cash-variance": "Cash Over / Short",
  "cashier-exceptions": "Cashier Exceptions",
  "refunds-report": "Refunds",
  "cash-movements": "Cash Movements",
};

const money = (value) => Number(value || 0);

const buildDateRange = (type, from, to) => ({
  type,
  from: type === "custom" ? from : null,
  to: type === "custom" ? to : null,
});

const getFilterCondition = (field, type, from, to) => {
  const params = [];
  let filter = "";

  switch (type) {
    case "custom":
      params.push(from, to);
      filter = `DATE(${field}) >= ? AND DATE(${field}) <= ?`;
      break;
    case "today":
      filter = `DATE(${field}) = CURDATE()`;
      break;
    case "this_month":
      filter = `YEAR(${field}) = YEAR(NOW()) AND MONTH(${field}) = MONTH(NOW())`;
      break;
    case "last_month":
      filter = `MONTH(${field}) = MONTH(DATE_ADD(NOW(), INTERVAL -1 MONTH)) AND YEAR(${field}) = YEAR(DATE_ADD(NOW(), INTERVAL -1 MONTH))`;
      break;
    case "last_7days":
      filter = `DATE(${field}) >= DATE_SUB(CURDATE(), INTERVAL 7 DAY) AND DATE(${field}) <= CURDATE()`;
      break;
    case "yesterday":
      filter = `DATE(${field}) = DATE_SUB(CURDATE(), INTERVAL 1 DAY)`;
      break;
    case "tomorrow":
      filter = `DATE(${field}) = DATE_ADD(CURDATE(), INTERVAL 1 DAY)`;
      break;
    default:
      filter = "1 = 1";
  }

  return { filter, params };
};

const query = async (conn, sql, params = []) => {
  const [rows] = await conn.query(sql, params);
  return rows;
};

const makeReport = ({ reportId, currency, store, type, from, to, summary = [], tables = [], charts = [] }) => ({
  reportId,
  title: REPORT_TITLES[reportId],
  currency,
  store,
  dateRange: buildDateRange(type, from, to),
  summary,
  tables,
  charts,
});

const getInvoiceTotals = async (conn, type, from, to, tenantIds) => {
  const { filter, params } = getFilterCondition("created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      COUNT(*) AS invoice_count,
      COALESCE(SUM(sub_total), 0) AS net_sales,
      COALESCE(SUM(discount_total), 0) AS discount_total,
      COALESCE(SUM(tax_total), 0) AS tax_total,
      COALESCE(SUM(service_charge_total), 0) AS service_charge_total,
      COALESCE(SUM(total), 0) AS total_sales,
      COALESCE(AVG(total), 0) AS average_order_value
    FROM invoices
    WHERE tenant_id IN (?) AND ${filter} AND ${nonVoidInvoiceFilter("")}
  `, [tenantIds, ...params]);
  return rows[0] || {};
};

const getOrderTotals = async (conn, type, from, to, tenantIds) => {
  const { filter, params } = getFilterCondition("date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COUNT(*) AS orders_count,
      SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_orders,
      SUM(CASE WHEN payment_status = 'pending' THEN 1 ELSE 0 END) AS unpaid_orders,
      COUNT(DISTINCT CASE WHEN customer_type = 'CUSTOMER' THEN customer_id END) AS repeat_customers
    FROM orders
    WHERE tenant_id IN (?) AND ${filter}
  `, [tenantIds, ...params]);

  return rows[0] || {};
};

const getTopSellingItems = async (conn, type, from, to, tenantIds) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  return query(conn, `
    SELECT
      mi.id,
      mi.title,
      COALESCE(mi.price, 0) AS price,
      COALESCE(mi.net_price, 0) AS net_price,
      COALESCE(SUM(oi.quantity), 0) AS quantity_sold,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS gross_sales
    FROM order_items oi
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE oi.tenant_id IN (?) AND oi.status <> 'cancelled' AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY mi.id, mi.title, mi.price, mi.net_price
    ORDER BY quantity_sold DESC
    LIMIT 20
  `, [tenantIds, ...params]);
};

const getPaymentRows = async (conn, type, from, to, tenantIds) => {
  const { filter, params } = getFilterCondition("i.created_at", type, from, to);
  return query(conn, `
    SELECT
      COALESCE(pt.title, 'Unassigned') AS payment_type,
      COUNT(i.id) AS invoice_count,
      COALESCE(SUM(i.total), 0) AS total
    FROM invoices i
    LEFT JOIN payment_types pt ON pt.id = i.payment_type_id AND pt.tenant_id = i.tenant_id
    WHERE i.tenant_id IN (?) AND ${filter} AND ${nonVoidInvoiceFilter()}
    GROUP BY i.payment_type_id, pt.title
    ORDER BY total DESC
  `, [tenantIds, ...params]);
};

const getSalesSummaryReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const [invoiceTotals, orderTotals, newCustomersRows, totalCustomersRows, topItems, payments] = await Promise.all([
    getInvoiceTotals(conn, type, from, to, tenantIds),
    getOrderTotals(conn, type, from, to, tenantIds),
    query(conn, `SELECT COUNT(*) AS new_customers FROM customers WHERE tenant_id IN (?) AND ${getFilterCondition("created_at", type, from, to).filter}`, [tenantIds, ...getFilterCondition("created_at", type, from, to).params]),
    query(conn, "SELECT COUNT(*) AS total_customers FROM customers WHERE tenant_id IN (?)", [tenantIds]),
    getTopSellingItems(conn, type, from, to, tenantIds),
    getPaymentRows(conn, type, from, to, tenantIds),
  ]);

  return makeReport({
    reportId: "sales-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Orders", value: orderTotals.orders_count || 0, type: "number" },
      { label: "Average Order Value", value: money(invoiceTotals.average_order_value), type: "money" },
      { label: "Total Customers", value: totalCustomersRows[0]?.total_customers || 0, type: "number" },
      { label: "New Customers", value: newCustomersRows[0]?.new_customers || 0, type: "number" },
      { label: "Repeat Customers", value: orderTotals.repeat_customers || 0, type: "number" },
      { label: "Revenue", value: money(invoiceTotals.total_sales), type: "money" },
      { label: "Net Sales", value: money(invoiceTotals.net_sales), type: "money" },
      { label: "Tax", value: money(invoiceTotals.tax_total), type: "money" },
      { label: "Service Charge", value: money(invoiceTotals.service_charge_total), type: "money" },
      { label: "Discount", value: money(invoiceTotals.discount_total), type: "money" },
    ],
    tables: [
      {
        title: "Top Selling Items",
        columns: [
          { key: "title", label: "Item" },
          { key: "quantity_sold", label: "Qty", type: "number" },
          { key: "gross_sales", label: "Gross Sales", type: "money" },
          { key: "price", label: "Price", type: "money" },
        ],
        rows: topItems,
      },
      {
        title: "Payments by Method",
        columns: [
          { key: "payment_type", label: "Payment Type" },
          { key: "invoice_count", label: "Invoices", type: "number" },
          { key: "total", label: "Total", type: "money" },
        ],
        rows: payments,
      },
    ],
    charts: [{ type: "pie", title: "Payments by Method", data: payments }],
  });
};

const getGrossSalesReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(mi.title, 'Deleted item') AS item,
      COALESCE(c.title, 'Uncategorized') AS category,
      COALESCE(SUM(oi.quantity), 0) AS quantity_sold,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS gross_sales
    FROM order_items oi
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
   WHERE oi.tenant_id IN (?) AND oi.status <> 'cancelled' AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY mi.id, mi.title, c.title
    ORDER BY gross_sales DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "gross-sales",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Gross Sales", value: rows.reduce((sum, row) => sum + money(row.gross_sales), 0), type: "money" },
      { label: "Items Sold", value: rows.reduce((sum, row) => sum + money(row.quantity_sold), 0), type: "number" },
      { label: "Selling Items", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Gross Sales by Item",
      columns: [
        { key: "item", label: "Item" },
        { key: "category", label: "Category" },
        { key: "quantity_sold", label: "Qty", type: "number" },
        { key: "gross_sales", label: "Gross Sales", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "bar", title: "Gross Sales by Item", data: rows.slice(0, 10) }],
  });
};

const getNetSalesReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const totals = await getInvoiceTotals(conn, type, from, to, tenantIds);
  const { filter, params } = getFilterCondition("created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      DATE(created_at) AS date,
      COUNT(*) AS invoices,
      COALESCE(SUM(sub_total), 0) AS net_sales,
      COALESCE(SUM(discount_total), 0) AS discount_total,
      COALESCE(SUM(tax_total), 0) AS tax_total,
      COALESCE(SUM(service_charge_total), 0) AS service_charge_total,
      COALESCE(SUM(total), 0) AS total_sales
    FROM invoices
    WHERE tenant_id IN (?) AND ${filter} AND ${nonVoidInvoiceFilter("")}
    GROUP BY DATE(created_at)
    ORDER BY date DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "net-sales",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Net Sales", value: money(totals.net_sales), type: "money" },
      { label: "Discount", value: money(totals.discount_total), type: "money" },
      { label: "Tax", value: money(totals.tax_total), type: "money" },
      { label: "Service Charge", value: money(totals.service_charge_total), type: "money" },
      { label: "Revenue", value: money(totals.total_sales), type: "money" },
    ],
    tables: [{
      title: "Net Sales by Date",
      columns: [
        { key: "date", label: "Date", type: "date" },
        { key: "invoices", label: "Invoices", type: "number" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "discount_total", label: "Discount", type: "money" },
        { key: "tax_total", label: "Tax", type: "money" },
        { key: "service_charge_total", label: "Service Charge", type: "money" },
        { key: "total_sales", label: "Revenue", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "line", title: "Net Sales Trend", data: [...rows].reverse() }],
  });
};

const getGroupedInvoiceReport = async ({ conn, reportId, type, from, to, tenantIds, currency, store, groupSelect, groupBy, orderBy = "revenue DESC", columns, tableTitle, summaryLabel }) => {
  const { filter, params } = getFilterCondition("i.created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      ${groupSelect},
      COUNT(i.id) AS invoices,
      COALESCE(SUM(i.sub_total), 0) AS net_sales,
      COALESCE(SUM(i.discount_total), 0) AS discount_total,
      COALESCE(SUM(i.tax_total), 0) AS tax_total,
      COALESCE(SUM(i.service_charge_total), 0) AS service_charge_total,
      COALESCE(SUM(i.total), 0) AS revenue,
      COALESCE(AVG(i.total), 0) AS average_order_value
    FROM invoices i
    WHERE i.tenant_id IN (?) AND ${filter} AND ${nonVoidInvoiceFilter()}
    GROUP BY ${groupBy}
    ORDER BY ${orderBy}
  `, [tenantIds, ...params]);

  return makeReport({
    reportId,
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: summaryLabel, value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Invoices", value: rows.reduce((sum, row) => sum + money(row.invoices), 0), type: "number" },
      { label: "Average Order Value", value: rows.length ? rows.reduce((sum, row) => sum + money(row.revenue), 0) / rows.reduce((sum, row) => sum + money(row.invoices), 0) : 0, type: "money" },
    ],
    tables: [{ title: tableTitle, columns, rows }],
    charts: [{ type: "bar", title: tableTitle, data: rows }],
  });
};

const getSalesByOrderTypeReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(NULLIF(o.delivery_type, ''), 'Unassigned') AS order_type,
      COUNT(o.id) AS orders,
      COALESCE(SUM(i.sub_total), 0) AS net_sales,
      COALESCE(SUM(i.total), 0) AS revenue,
      COALESCE(AVG(i.total), 0) AS average_order_value
    FROM orders o
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    WHERE o.tenant_id IN (?) AND ${filter}
    GROUP BY COALESCE(NULLIF(o.delivery_type, ''), 'Unassigned')
    ORDER BY revenue DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "sales-by-order-type",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Order Types", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Sales by Order Type",
      columns: [
        { key: "order_type", label: "Order Type" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "average_order_value", label: "AOV", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "bar", title: "Revenue by Order Type", data: rows }],
  });
};

/**
 * Delivery apps (Grab, Foodpanda, ...): paid orders, revenue net of refunds,
 * and estimated commission at each app's current rate. Each invoice is
 * counted once even if it ever covered several orders.
 */
const getSalesByDeliveryAppReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      dp.name AS delivery_app,
      oc.orders,
      COALESCE(g.revenue, 0) AS revenue,
      dp.commission_percent,
      ROUND(COALESCE(g.revenue, 0) * dp.commission_percent / 100, 2) AS commission,
      ROUND(COALESCE(g.revenue, 0) * (100 - dp.commission_percent) / 100, 2) AS net_after_commission
    FROM delivery_platforms dp
    JOIN (
      SELECT o.delivery_platform_id AS pid, COUNT(*) AS orders
      FROM orders o
      WHERE o.tenant_id IN (?) AND o.delivery_platform_id IS NOT NULL AND o.invoice_id IS NOT NULL
        AND o.status <> 'cancelled' AND ${filter}
      GROUP BY o.delivery_platform_id
    ) oc ON oc.pid = dp.id
    LEFT JOIN (
      SELECT d.pid, SUM(i.total - COALESCE(i.refunded_total, 0)) AS revenue
      FROM (
        SELECT DISTINCT o.delivery_platform_id AS pid, o.invoice_id, o.tenant_id
        FROM orders o
        WHERE o.tenant_id IN (?) AND o.delivery_platform_id IS NOT NULL AND o.invoice_id IS NOT NULL
          AND o.status <> 'cancelled' AND ${filter}
      ) d
      JOIN invoices i ON i.id = d.invoice_id AND i.tenant_id = d.tenant_id AND ${nonVoidInvoiceFilter()}
      GROUP BY d.pid
    ) g ON g.pid = dp.id
    WHERE dp.tenant_id IN (?)
    ORDER BY revenue DESC
  `, [tenantIds, ...params, tenantIds, ...params, tenantIds]);

  const total = (key) => rows.reduce((sum, row) => sum + money(row[key]), 0);
  return makeReport({
    reportId: "sales-by-delivery-app",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "App Revenue", value: total("revenue"), type: "money" },
      { label: "Est. Commission", value: total("commission"), type: "money" },
      { label: "Net After Commission", value: total("net_after_commission"), type: "money" },
      { label: "App Orders", value: total("orders"), type: "number" },
    ],
    tables: [{
      title: "Sales by Delivery App",
      columns: [
        { key: "delivery_app", label: "Delivery App" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "commission_percent", label: "Commission %", type: "number" },
        { key: "commission", label: "Est. Commission", type: "money" },
        { key: "net_after_commission", label: "Net After Commission", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "bar", title: "Revenue by Delivery App", data: rows }],
  });
};

const getSalesByTableReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(st.table_title, 'No table') AS table_title,
      COALESCE(st.floor, '-') AS floor,
      COUNT(o.id) AS orders,
      COALESCE(SUM(i.sub_total), 0) AS net_sales,
      COALESCE(SUM(i.total), 0) AS revenue,
      COALESCE(AVG(i.total), 0) AS average_order_value
    FROM orders o
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    LEFT JOIN store_tables st ON st.id = o.table_id AND st.tenant_id = o.tenant_id
    WHERE o.tenant_id IN (?) AND ${filter}
    GROUP BY st.id, st.table_title, st.floor
    ORDER BY revenue DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "sales-by-table",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Tables", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Sales by Table",
      columns: [
        { key: "table_title", label: "Table" },
        { key: "floor", label: "Floor" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "average_order_value", label: "AOV", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "bar", title: "Revenue by Table", data: rows.slice(0, 12) }],
  });
};

const getInvoiceDetailReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("i.created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      i.tenant_id AS business_tenant_id,
      i.id AS invoice_id,
      i.created_at,
      i.status,
      COALESCE(c.name, o.customer_id, 'Walk-in') AS customer,
      COALESCE(pt.title, 'Unassigned') AS payment_type,
      COALESCE(o.delivery_type, '-') AS order_type,
      COALESCE(i.sub_total, 0) AS net_sales,
      COALESCE(i.discount_total, 0) AS discount_total,
      COALESCE(i.tax_total, 0) AS tax_total,
      COALESCE(i.service_charge_total, 0) AS service_charge_total,
      COALESCE(i.total, 0) AS total
    FROM invoices i
    LEFT JOIN orders o ON o.invoice_id = i.id AND o.tenant_id = i.tenant_id
    LEFT JOIN customers c ON c.phone = o.customer_id AND c.tenant_id = o.tenant_id
    LEFT JOIN payment_types pt ON pt.id = i.payment_type_id AND pt.tenant_id = i.tenant_id
    WHERE i.tenant_id IN (?) AND ${filter}
    ORDER BY i.created_at DESC, i.id DESC
    LIMIT 1000
  `, [tenantIds, ...params]);

  // VOID invoices stay visible here for audit but must not count toward revenue.
  const nonVoidRows = rows.filter((row) => row.status !== "VOID");

  return makeReport({
    reportId: "invoice-detail",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Invoices", value: rows.length, type: "number" },
      { label: "Revenue", value: nonVoidRows.reduce((sum, row) => sum + money(row.total), 0), type: "money" },
      { label: "Net Sales", value: nonVoidRows.reduce((sum, row) => sum + money(row.net_sales), 0), type: "money" },
   {
                label: "Discount",
                value: nonVoidRows.reduce(
                    (sum, row) => sum + money(row.discount_total),
                    0
                ),
                type: "money",
            },
    ],
    tables: [{
      title: "Invoice Detail",
      columns: [
        { key: "invoice_id", label: "Invoice" },
        { key: "created_at", label: "Created", type: "datetime" },
        { key: "status", label: "Status" },
        { key: "customer", label: "Customer" },
        { key: "payment_type", label: "Payment" },
        { key: "order_type", label: "Order Type" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "discount_total", label: "Discount", type: "money" },
        { key: "tax_total", label: "Tax", type: "money" },
        { key: "service_charge_total", label: "Service", type: "money" },
        { key: "total", label: "Total", type: "money" },
      ],
      rows,
    }],
  });
};

const getVoidsCancellationsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      oi.tenant_id AS business_tenant_id,
      oi.id AS order_item_id,
      oi.order_id,
      oi.date,
      COALESCE(oi.custom_title, mi.title, 'Deleted item') AS item,
      COALESCE(oi.quantity, 0) AS quantity,
      COALESCE(oi.price, 0) AS price,
      COALESCE(oi.price * oi.quantity, 0) AS lost_sales,
      oi.status,
      oi.notes,
      oi.adjust_reason AS reason,
      oi.adjusted_by,
      oi.adjust_approved_by AS approved_by
    FROM order_items oi
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    WHERE oi.tenant_id IN (?) AND oi.status = 'cancelled' AND ${filter}
    ORDER BY oi.date DESC
  `, [tenantIds, ...params]);

  const orderFilter = getFilterCondition("date", type, from, to);
  const cancelledOrders = await query(conn, `
    SELECT COUNT(*) AS cancelled_orders
    FROM orders
    WHERE tenant_id IN (?) AND status = 'cancelled' AND ${orderFilter.filter}
  `, [tenantIds, ...orderFilter.params]);

  // Void invoices are kept visible here for audit -- this report is the
  // existing home for "things that didn't become revenue".
  const invoiceFilter = getFilterCondition("i.voided_at", type, from, to);
  const voidedInvoices = await query(conn, `
    SELECT
      i.tenant_id AS business_tenant_id,
      i.id AS invoice_id,
      i.voided_at,
      i.voided_by,
      i.void_reason,
      COALESCE(i.total, 0) AS total
    FROM invoices i
    WHERE i.tenant_id IN (?) AND i.status = 'VOID' AND ${invoiceFilter.filter}
    ORDER BY i.voided_at DESC
  `, [tenantIds, ...invoiceFilter.params]);

  // Line comps / discounts / voids recorded from the POS with a reason.
  const adjFilter = getFilterCondition("a.created_at", type, from, to);
  const adjustments = await query(conn, `
    SELECT
      a.tenant_id AS business_tenant_id,
      a.created_at,
      a.order_id,
      a.action,
      COALESCE(a.item_title, 'Item') AS item,
      a.quantity,
      a.amount,
      REPLACE(a.reason_code, '_', ' ') AS reason,
      a.note,
      a.performed_by,
      a.approved_by,
      IF(a.sent_to_kitchen = 1, 'After send', 'Before send') AS stage
    FROM pos_line_adjustments a
    WHERE a.tenant_id IN (?) AND ${adjFilter.filter}
      AND (a.order_id IS NOT NULL OR a.sent_to_kitchen = 1)
    ORDER BY a.created_at DESC
  `, [tenantIds, ...adjFilter.params]).catch(() => []);
  const sumAction = (action) => adjustments
    .filter((r) => r.action === action)
    .reduce((sum, r) => sum + money(r.amount), 0);

  return makeReport({
    reportId: "voids-cancellations",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Cancelled Orders", value: cancelledOrders[0]?.cancelled_orders || 0, type: "number" },
      { label: "Cancelled Items", value: rows.length, type: "number" },
      { label: "Lost Sales", value: rows.reduce((sum, row) => sum + money(row.lost_sales), 0), type: "money" },
      { label: "Voided Invoices", value: voidedInvoices.length, type: "number" },
      { label: "Voided Amount", value: voidedInvoices.reduce((sum, row) => sum + money(row.total), 0), type: "money" },
      { label: "Comped Value", value: sumAction("comp"), type: "money" },
      { label: "Line Discounts", value: sumAction("discount"), type: "money" },
    ],
    tables: [{
      title: "Cancelled Items",
      columns: [
        { key: "date", label: "Date", type: "datetime" },
        { key: "order_id", label: "Order" },
        { key: "item", label: "Item" },
        { key: "quantity", label: "Qty", type: "number" },
        { key: "price", label: "Price", type: "money" },
        { key: "lost_sales", label: "Lost Sales", type: "money" },
        { key: "reason", label: "Reason" },
        { key: "approved_by", label: "Approved By" },
        { key: "notes", label: "Notes" },
      ],
      rows,
    }, {
      title: "Voided Invoices",
      columns: [
        { key: "invoice_id", label: "Invoice" },
        { key: "voided_at", label: "Voided At", type: "datetime" },
        { key: "voided_by", label: "Voided By" },
        { key: "total", label: "Amount", type: "money" },
        { key: "void_reason", label: "Reason" },
      ],
      rows: voidedInvoices,
    }, {
      title: "Comps, Discounts & Voids",
      columns: [
        { key: "created_at", label: "Date", type: "datetime" },
        { key: "order_id", label: "Order" },
        { key: "action", label: "Action" },
        { key: "item", label: "Item" },
        { key: "quantity", label: "Qty", type: "number" },
        { key: "amount", label: "Value", type: "money" },
        { key: "reason", label: "Reason" },
        { key: "stage", label: "When" },
        { key: "performed_by", label: "By" },
        { key: "approved_by", label: "Approved By" },
        { key: "note", label: "Note" },
      ],
      rows: adjustments,
    }],
  });
};

const getAverageOrderValueReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const totals = await getInvoiceTotals(conn, type, from, to, tenantIds);
  const { filter, params } = getFilterCondition("created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      DATE(created_at) AS date,
      COUNT(*) AS invoices,
      COALESCE(SUM(total), 0) AS revenue,
      COALESCE(AVG(total), 0) AS average_order_value
    FROM invoices
    WHERE tenant_id IN (?) AND ${filter}  AND ${nonVoidInvoiceFilter("")}
    GROUP BY DATE(created_at)
    ORDER BY date DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "average-order-value",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Average Order Value", value: money(totals.average_order_value), type: "money" },
      { label: "Invoices", value: totals.invoice_count || 0, type: "number" },
      { label: "Revenue", value: money(totals.total_sales), type: "money" },
    ],
    tables: [{
      title: "Average Order Value by Date",
      columns: [
        { key: "date", label: "Date", type: "date" },
        { key: "invoices", label: "Invoices", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "average_order_value", label: "AOV", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "line", title: "AOV Trend", data: [...rows].reverse() }],
  });
};

const getPaymentSummaryReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await getPaymentRows(conn, type, from, to, tenantIds);
  const total = rows.reduce((sum, row) => sum + money(row.total), 0);

  return makeReport({
    reportId: "payment-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Payments", value: total, type: "money" },
      { label: "Invoices", value: rows.reduce((sum, row) => sum + money(row.invoice_count), 0), type: "number" },
      { label: "Payment Types", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Payment Summary",
      columns: [
        { key: "payment_type", label: "Payment Type" },
        { key: "invoice_count", label: "Invoices", type: "number" },
        { key: "total", label: "Total", type: "money" },
        { key: "share", label: "Share %" },
      ],
      rows: rows.map((row) => ({ ...row, share: total ? `${((money(row.total) / total) * 100).toFixed(2)}%` : "0.00%" })),
    }],
    charts: [{ type: "pie", title: "Payment Mix", data: rows }],
  });
};

const getPaymentKeywordReport = async (conn, type, from, to, tenantIds, currency, store, reportId, title, keywords) => {
  const { filter, params } = getFilterCondition("i.created_at", type, from, to);
  const keywordFilter = keywords.map(() => "LOWER(COALESCE(pt.title, '')) LIKE ?").join(" OR ");
  const rows = await query(conn, `
    SELECT
      i.tenant_id AS business_tenant_id,
      i.id AS invoice_id,
      i.created_at,
      COALESCE(pt.title, 'Unassigned') AS payment_type,
      COALESCE(i.sub_total, 0) AS net_sales,
      COALESCE(i.discount_total, 0) AS discount_total,
      COALESCE(i.tax_total, 0) AS tax_total,
      COALESCE(i.service_charge_total, 0) AS service_charge_total,
      COALESCE(i.total, 0) AS total
    FROM invoices i
    LEFT JOIN payment_types pt ON pt.id = i.payment_type_id AND pt.tenant_id = i.tenant_id
    WHERE i.tenant_id IN (?) AND ${filter} AND (${keywordFilter}) AND ${nonVoidInvoiceFilter()}
    ORDER BY i.created_at DESC, i.id DESC
  `, [tenantIds, ...params, ...keywords.map((keyword) => `%${keyword}%`)]);

  return makeReport({
    reportId,
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: title, value: rows.reduce((sum, row) => sum + money(row.total), 0), type: "money" },
      { label: "Invoices", value: rows.length, type: "number" },
      { label: "Total Discount", value: rows.reduce((sum, row) => sum + money(row.discount_total), 0), type: "money" },
      { label: "Average Payment", value: rows.length ? rows.reduce((sum, row) => sum + money(row.total), 0) / rows.length : 0, type: "money" },
    ],
    tables: [{
      title,
      columns: [
        { key: "invoice_id", label: "Invoice" },
        { key: "created_at", label: "Created", type: "datetime" },
        { key: "payment_type", label: "Payment Type" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "discount_total", label: "Discount", type: "money" },
        { key: "tax_total", label: "Tax", type: "money" },
        { key: "service_charge_total", label: "Service", type: "money" },
        { key: "total", label: "Total", type: "money" },
      ],
      rows,
    }],
  });
};

const getUnpaidOrdersReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      o.id AS order_id,
      o.date,
      COALESCE(o.delivery_type, '-') AS order_type,
      COALESCE(st.table_title, '-') AS table_title,
      COALESCE(c.name, o.customer_id, 'Walk-in') AS customer,
      o.status,
      o.payment_status,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS estimated_total
    FROM orders o
    LEFT JOIN order_items oi ON oi.order_id = o.id AND oi.tenant_id = o.tenant_id AND oi.status <> 'cancelled'
    LEFT JOIN customers c ON c.phone = o.customer_id AND c.tenant_id = o.tenant_id
    LEFT JOIN store_tables st ON st.id = o.table_id AND st.tenant_id = o.tenant_id
    WHERE o.tenant_id IN (?) AND o.payment_status = 'pending' AND ${filter}
    GROUP BY o.id, o.date, o.delivery_type, st.table_title, c.name, o.customer_id, o.status, o.payment_status
    ORDER BY o.date DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "unpaid-orders",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Unpaid Orders", value: rows.length, type: "number" },
      { label: "Estimated Total", value: rows.reduce((sum, row) => sum + money(row.estimated_total), 0), type: "money" },
      { label: "Customers", value: new Set(rows.map((row) => row.customer)).size, type: "number" },
    ],
    tables: [{
      title: "Unpaid Orders",
      columns: [
        { key: "order_id", label: "Order" },
        { key: "date", label: "Date", type: "datetime" },
        { key: "order_type", label: "Order Type" },
        { key: "table_title", label: "Table" },
        { key: "customer", label: "Customer" },
        { key: "status", label: "Status" },
        { key: "estimated_total", label: "Estimated Total", type: "money" },
      ],
      rows,
    }],
  });
};

const getPaymentTypeMixReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await getPaymentRows(conn, type, from, to, tenantIds);
  const total = rows.reduce((sum, row) => sum + money(row.total), 0);
  const reportRows = rows.map((row) => ({
    ...row,
    share: total ? `${((money(row.total) / total) * 100).toFixed(2)}%` : "0.00%",
  }));

  return makeReport({
    reportId: "payment-type-mix",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Payment Total", value: total, type: "money" },
      { label: "Top Payment Type", value: reportRows[0]?.payment_type || "-", type: "text" },
      { label: "Payment Types", value: reportRows.length, type: "number" },
    ],
    tables: [{
      title: "Payment Type Mix",
      columns: [
        { key: "payment_type", label: "Payment Type" },
        { key: "invoice_count", label: "Invoices", type: "number" },
        { key: "total", label: "Total", type: "money" },
        { key: "share", label: "Share %" },
      ],
      rows: reportRows,
    }],
    charts: [{ type: "pie", title: "Payment Type Mix", data: reportRows }],
  });
};

const getItemSalesRows = async (conn, type, from, to, tenantIds, orderBy = "gross_sales DESC") => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  return query(conn, `
    SELECT
      mi.id AS item_id,
      COALESCE(mi.title, 'Deleted item') AS item,
      COALESCE(c.title, 'Uncategorized') AS category,
      COALESCE(mi.price, 0) AS current_price,
      COALESCE(mi.net_price, 0) AS current_net_price,
      COALESCE(SUM(oi.quantity), 0) AS quantity_sold,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS gross_sales,
      COALESCE(AVG(oi.price), 0) AS average_sold_price
    FROM order_items oi
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE oi.tenant_id IN (?) AND oi.status <> 'cancelled' AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY mi.id, mi.title, c.title, mi.price, mi.net_price
    ORDER BY ${orderBy}
  `, [tenantIds, ...params]);
};

const makeItemSalesReport = ({ reportId, title, rows, currency, store, type, from, to }) => makeReport({
  reportId,
  currency,
  store,
  type,
  from,
  to,
  summary: [
    { label: "Gross Sales", value: rows.reduce((sum, row) => sum + money(row.gross_sales), 0), type: "money" },
    { label: "Quantity Sold", value: rows.reduce((sum, row) => sum + money(row.quantity_sold), 0), type: "number" },
    { label: "Items", value: rows.length, type: "number" },
  ],
  tables: [{
    title,
    columns: [
      { key: "item", label: "Item" },
      { key: "category", label: "Category" },
      { key: "quantity_sold", label: "Qty", type: "number" },
      { key: "gross_sales", label: "Gross Sales", type: "money" },
      { key: "average_sold_price", label: "Avg Sold Price", type: "money" },
      { key: "current_price", label: "Current Price", type: "money" },
    ],
    rows,
  }],
  charts: [{ type: "bar", title, data: rows.slice(0, 12) }],
});

const getTopSellingItemsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await getItemSalesRows(conn, type, from, to, tenantIds, "quantity_sold DESC, gross_sales DESC");
  return makeItemSalesReport({ reportId: "top-selling-items", title: "Top Selling Items", rows: rows.slice(0, 50), currency, store, type, from, to });
};

const getLowSellingItemsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      mi.id AS item_id,
      COALESCE(mi.title, 'Untitled item') AS item,
      COALESCE(c.title, 'Uncategorized') AS category,
      COALESCE(mi.price, 0) AS current_price,
      COALESCE(mi.net_price, 0) AS current_net_price,
      COALESCE(SUM(CASE WHEN oi.status <> 'cancelled' AND ${filter} AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()})) THEN oi.quantity ELSE 0 END), 0) AS quantity_sold,
      COALESCE(SUM(CASE WHEN oi.status <> 'cancelled' AND ${filter} AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()})) THEN oi.price * oi.quantity ELSE 0 END), 0) AS gross_sales,
      COALESCE(AVG(CASE WHEN oi.status <> 'cancelled' AND ${filter} AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()})) THEN oi.price ELSE NULL END), 0) AS average_sold_price
    FROM menu_items mi
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN order_items oi ON oi.item_id = mi.id AND oi.tenant_id = mi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE mi.tenant_id IN (?)
    GROUP BY mi.id, mi.title, c.title, mi.price, mi.net_price
    ORDER BY quantity_sold ASC, gross_sales ASC, mi.title ASC
  `, [...params, ...params, ...params, tenantIds]);

  return makeItemSalesReport({ reportId: "low-selling-items", title: "Low Selling Items", rows: rows.slice(0, 50), currency, store, type, from, to });
};

const getItemSalesReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await getItemSalesRows(conn, type, from, to, tenantIds);
  return makeItemSalesReport({ reportId: "item-sales", title: "Item Sales", rows, currency, store, type, from, to });
};

const getCategorySalesReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(c.title, 'Uncategorized') AS category,
      COUNT(DISTINCT oi.item_id) AS items_sold,
      COALESCE(SUM(oi.quantity), 0) AS quantity_sold,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS gross_sales,
      COALESCE(AVG(oi.price), 0) AS average_sold_price
    FROM order_items oi
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE oi.tenant_id IN (?) AND oi.status <> 'cancelled' AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY c.id, c.title
    ORDER BY gross_sales DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "category-sales",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Gross Sales", value: rows.reduce((sum, row) => sum + money(row.gross_sales), 0), type: "money" },
      { label: "Quantity Sold", value: rows.reduce((sum, row) => sum + money(row.quantity_sold), 0), type: "number" },
      { label: "Categories", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Category Sales",
      columns: [
        { key: "category", label: "Category" },
        { key: "items_sold", label: "Items", type: "number" },
        { key: "quantity_sold", label: "Qty", type: "number" },
        { key: "gross_sales", label: "Gross Sales", type: "money" },
        { key: "average_sold_price", label: "Avg Sold Price", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "bar", title: "Category Sales", data: rows }],
  });
};

const getVariantSalesReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(mi.title, 'Deleted item') AS item,
      COALESCE(miv.title, 'Base item') AS variant,
      COALESCE(SUM(oi.quantity), 0) AS quantity_sold,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS gross_sales,
      COALESCE(AVG(oi.price), 0) AS average_sold_price,
      COALESCE(miv.price, mi.price, 0) AS current_price
    FROM order_items oi
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    LEFT JOIN menu_item_variants miv ON miv.id = oi.variant_id AND miv.item_id = oi.item_id AND miv.tenant_id = oi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE oi.tenant_id IN (?) AND oi.status <> 'cancelled' AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY mi.id, mi.title, miv.id, miv.title, miv.price, mi.price
    ORDER BY gross_sales DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "variant-sales",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Gross Sales", value: rows.reduce((sum, row) => sum + money(row.gross_sales), 0), type: "money" },
      { label: "Quantity Sold", value: rows.reduce((sum, row) => sum + money(row.quantity_sold), 0), type: "number" },
      { label: "Variants", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Variant Sales",
      columns: [
        { key: "item", label: "Item" },
        { key: "variant", label: "Variant" },
        { key: "quantity_sold", label: "Qty", type: "number" },
        { key: "gross_sales", label: "Gross Sales", type: "money" },
        { key: "average_sold_price", label: "Avg Sold Price", type: "money" },
        { key: "current_price", label: "Current Price", type: "money" },
      ],
      rows,
    }],
  });
};

const getAddonSalesReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(mi.title, 'Deleted item') AS item,
      COALESCE(mia.title, CONCAT('Addon #', addon_ids.addon_id)) AS addon,
      COALESCE(mia.price, 0) AS addon_price,
      COUNT(*) AS order_lines,
      COALESCE(SUM(oi.quantity), 0) AS quantity_sold,
      COALESCE(SUM(mia.price * oi.quantity), 0) AS addon_sales
    FROM order_items oi
    JOIN JSON_TABLE(
      CASE WHEN JSON_VALID(oi.addons) THEN oi.addons ELSE '[]' END,
      '$[*]' COLUMNS (addon_id INT PATH '$')
    ) addon_ids
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    LEFT JOIN menu_item_addons mia ON mia.id = addon_ids.addon_id AND mia.item_id = oi.item_id AND mia.tenant_id = oi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE oi.tenant_id IN (?) AND oi.status <> 'cancelled' AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY mi.id, mi.title, addon_ids.addon_id, mia.title, mia.price
    ORDER BY addon_sales DESC, quantity_sold DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "addon-sales",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Addon Sales", value: rows.reduce((sum, row) => sum + money(row.addon_sales), 0), type: "money" },
      { label: "Quantity Sold", value: rows.reduce((sum, row) => sum + money(row.quantity_sold), 0), type: "number" },
      { label: "Addons", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Addon Sales",
      columns: [
        { key: "item", label: "Item" },
        { key: "addon", label: "Addon" },
        { key: "order_lines", label: "Lines", type: "number" },
        { key: "quantity_sold", label: "Qty", type: "number" },
        { key: "addon_price", label: "Addon Price", type: "money" },
        { key: "addon_sales", label: "Addon Sales", type: "money" },
      ],
      rows,
    }],
  });
};

const getMenuPriceAuditReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const itemRows = await query(conn, `
    SELECT
      mi.tenant_id AS business_tenant_id,
      'Item' AS type,
      mi.title AS item,
      '-' AS option_name,
      COALESCE(c.title, 'Uncategorized') AS category,
      COALESCE(mi.price, 0) AS price,
      COALESCE(mi.net_price, 0) AS net_price,
      COALESCE(t.title, '-') AS tax,
      COALESCE(t.rate, 0) AS tax_rate,
      CASE WHEN mi.is_enabled = 1 THEN 'Enabled' ELSE 'Disabled' END AS status
    FROM menu_items mi
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN taxes t ON t.id = mi.tax_id AND t.tenant_id = mi.tenant_id
    WHERE mi.tenant_id IN (?)
    ORDER BY mi.title ASC
  `, [tenantIds]);

  const variantRows = await query(conn, `
    SELECT
      miv.tenant_id AS business_tenant_id,
      'Variant' AS type,
      mi.title AS item,
      miv.title AS option_name,
      COALESCE(c.title, 'Uncategorized') AS category,
      COALESCE(miv.price, 0) AS price,
      COALESCE(mi.net_price, 0) AS net_price,
      COALESCE(t.title, '-') AS tax,
      COALESCE(t.rate, 0) AS tax_rate,
      CASE WHEN mi.is_enabled = 1 THEN 'Enabled' ELSE 'Disabled' END AS status
    FROM menu_item_variants miv
    INNER JOIN menu_items mi ON mi.id = miv.item_id AND mi.tenant_id = miv.tenant_id
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN taxes t ON t.id = mi.tax_id AND t.tenant_id = mi.tenant_id
    WHERE miv.tenant_id IN (?)
    ORDER BY mi.title ASC, miv.title ASC
  `, [tenantIds]);

  const addonRows = await query(conn, `
    SELECT
      mia.tenant_id AS business_tenant_id,
      'Addon' AS type,
      mi.title AS item,
      mia.title AS option_name,
      COALESCE(c.title, 'Uncategorized') AS category,
      COALESCE(mia.price, 0) AS price,
      COALESCE(mi.net_price, 0) AS net_price,
      COALESCE(t.title, '-') AS tax,
      COALESCE(t.rate, 0) AS tax_rate,
      CASE WHEN mi.is_enabled = 1 THEN 'Enabled' ELSE 'Disabled' END AS status
    FROM menu_item_addons mia
    INNER JOIN menu_items mi ON mi.id = mia.item_id AND mi.tenant_id = mia.tenant_id
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN taxes t ON t.id = mi.tax_id AND t.tenant_id = mi.tenant_id
    WHERE mia.tenant_id IN (?)
    ORDER BY mi.title ASC, mia.title ASC
  `, [tenantIds]);

  const rows = [...itemRows, ...variantRows, ...addonRows];

  return makeReport({
    reportId: "menu-price-audit",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Items", value: itemRows.length, type: "number" },
      { label: "Variants", value: variantRows.length, type: "number" },
      { label: "Addons", value: addonRows.length, type: "number" },
    ],
    tables: [{
      title: "Menu Price Audit",
      columns: [
        { key: "type", label: "Type" },
        { key: "item", label: "Item" },
        { key: "option_name", label: "Option" },
        { key: "category", label: "Category" },
        { key: "price", label: "Price", type: "money" },
        { key: "net_price", label: "Net Price", type: "money" },
        { key: "tax", label: "Tax" },
        { key: "tax_rate", label: "Tax Rate", type: "number" },
        { key: "status", label: "Status" },
      ],
      rows,
    }],
  });
};

const getCustomerSummaryReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const customerFilter = getFilterCondition("created_at", type, from, to);
  const orderFilter = getFilterCondition("o.date", type, from, to);

  const [totals, newCustomers, activeCustomers, topCustomers] = await Promise.all([
    query(conn, `
      SELECT
        COUNT(*) AS total_customers,
        SUM(CASE WHEN is_member = 1 THEN 1 ELSE 0 END) AS member_customers,
        SUM(CASE WHEN is_member = 0 THEN 1 ELSE 0 END) AS non_member_customers
      FROM customers
      WHERE tenant_id IN (?)
    `, [tenantIds]),
    query(conn, `
      SELECT COUNT(*) AS new_customers
      FROM customers
      WHERE tenant_id IN (?) AND ${customerFilter.filter}
    `, [tenantIds, ...customerFilter.params]),
    query(conn, `
      SELECT COUNT(DISTINCT o.customer_id) AS active_customers
      FROM orders o
      WHERE o.tenant_id IN (?) AND o.customer_type = 'CUSTOMER' AND o.customer_id IS NOT NULL AND ${orderFilter.filter}
    `, [tenantIds, ...orderFilter.params]),
    query(conn, `
      SELECT
        c.phone,
        c.name,
        c.email,
        c.is_member,
        COUNT(o.id) AS orders,
        COALESCE(SUM(i.total), 0) AS revenue,
        COALESCE(AVG(i.total), 0) AS average_order_value
      FROM customers c
      LEFT JOIN orders o ON o.customer_id = c.phone AND o.tenant_id = c.tenant_id AND ${orderFilter.filter}
      LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
      WHERE c.tenant_id IN (?)
      GROUP BY c.phone, c.name, c.email, c.is_member
      HAVING orders > 0
      ORDER BY revenue DESC
      LIMIT 25
    `, [...orderFilter.params, tenantIds]),
  ]);

  return makeReport({
    reportId: "customer-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Total Customers", value: totals[0]?.total_customers || 0, type: "number" },
      { label: "New Customers", value: newCustomers[0]?.new_customers || 0, type: "number" },
      { label: "Active Customers", value: activeCustomers[0]?.active_customers || 0, type: "number" },
      { label: "Members", value: totals[0]?.member_customers || 0, type: "number" },
    ],
    tables: [{
      title: "Top Active Customers",
      columns: [
        { key: "name", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "email", label: "Email" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "average_order_value", label: "AOV", type: "money" },
      ],
      rows: topCustomers,
    }],
  });
};

const getNewCustomersReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      tenant_id AS business_tenant_id,
      phone,
      name,
      email,
      birth_date,
      gender,
      CASE WHEN is_member = 1 THEN 'Member' ELSE 'Guest' END AS membership,
      created_at
    FROM customers
    WHERE tenant_id IN (?) AND ${filter}
    ORDER BY created_at DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "new-customers",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "New Customers", value: rows.length, type: "number" },
      { label: "Members", value: rows.filter((row) => row.membership === "Member").length, type: "number" },
      { label: "With Email", value: rows.filter((row) => row.email).length, type: "number" },
    ],
    tables: [{
      title: "New Customers",
      columns: [
        { key: "created_at", label: "Created", type: "datetime" },
        { key: "name", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "email", label: "Email" },
        { key: "gender", label: "Gender" },
        { key: "membership", label: "Membership" },
      ],
      rows,
    }],
  });
};

const getReturningCustomersReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      c.phone,
      COALESCE(c.name, o.customer_id) AS name,
      c.email,
      CASE WHEN c.is_member = 1 THEN 'Member' ELSE 'Guest' END AS membership,
      COUNT(o.id) AS orders,
      COALESCE(SUM(i.total), 0) AS revenue,
      MAX(o.date) AS last_order_at
    FROM orders o
    LEFT JOIN customers c ON c.phone = o.customer_id AND c.tenant_id = o.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    WHERE o.tenant_id IN (?) AND o.customer_type = 'CUSTOMER' AND o.customer_id IS NOT NULL AND ${filter}
    GROUP BY c.phone, c.name, c.email, c.is_member, o.customer_id
    ORDER BY orders DESC, revenue DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "returning-customers",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Returning Customers", value: rows.length, type: "number" },
      { label: "Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
    ],
    tables: [{
      title: "Returning Customers",
      columns: [
        { key: "name", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "email", label: "Email" },
        { key: "membership", label: "Membership" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "last_order_at", label: "Last Order", type: "datetime" },
      ],
      rows,
    }],
  });
};

const getTopCustomersReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      c.phone,
      COALESCE(c.name, o.customer_id, 'Walk-in') AS name,
      c.email,
      CASE WHEN c.is_member = 1 THEN 'Member' ELSE 'Guest' END AS membership,
      COUNT(o.id) AS orders,
      COALESCE(SUM(i.total), 0) AS revenue,
      COALESCE(AVG(i.total), 0) AS average_order_value,
      MAX(o.date) AS last_order_at
    FROM orders o
    LEFT JOIN customers c ON c.phone = o.customer_id AND c.tenant_id = o.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    WHERE o.tenant_id IN (?) AND o.customer_type = 'CUSTOMER' AND ${filter}
    GROUP BY c.phone, c.name, c.email, c.is_member, o.customer_id
    ORDER BY revenue DESC, orders DESC
    LIMIT 100
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "top-customers",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Top Customer Revenue", value: rows[0]?.revenue || 0, type: "money" },
      { label: "Customers", value: rows.length, type: "number" },
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
    ],
    tables: [{
      title: "Top Customers",
      columns: [
        { key: "name", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "email", label: "Email" },
        { key: "membership", label: "Membership" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "average_order_value", label: "AOV", type: "money" },
        { key: "last_order_at", label: "Last Order", type: "datetime" },
      ],
      rows,
    }],
  });
};

const getCustomerBirthdaysReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await query(conn, `
    SELECT
      tenant_id AS business_tenant_id,
      phone,
      name,
      email,
      birth_date,
      gender,
      CASE WHEN is_member = 1 THEN 'Member' ELSE 'Guest' END AS membership,
      CASE
        WHEN birth_date IS NULL THEN NULL
        ELSE DATEDIFF(
          STR_TO_DATE(CONCAT(YEAR(CURDATE()) + (DATE_FORMAT(birth_date, '%m-%d') < DATE_FORMAT(CURDATE(), '%m-%d')), '-', DATE_FORMAT(birth_date, '%m-%d')), '%Y-%m-%d'),
          CURDATE()
        )
      END AS days_until_birthday
    FROM customers
    WHERE tenant_id IN (?) AND birth_date IS NOT NULL
    ORDER BY days_until_birthday ASC, name ASC
    LIMIT 100
  `, [tenantIds]);

  return makeReport({
    reportId: "customer-birthdays",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Customers with Birthdays", value: rows.length, type: "number" },
      { label: "Next 7 Days", value: rows.filter((row) => Number(row.days_until_birthday) <= 7).length, type: "number" },
      { label: "Next 30 Days", value: rows.filter((row) => Number(row.days_until_birthday) <= 30).length, type: "number" },
    ],
    tables: [{
      title: "Upcoming Birthdays",
      columns: [
        { key: "days_until_birthday", label: "Days", type: "number" },
        { key: "name", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "email", label: "Email" },
        { key: "birth_date", label: "Birth Date", type: "date" },
        { key: "membership", label: "Membership" },
      ],
      rows,
    }],
  });
};

const getMemberCustomersReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await query(conn, `
    SELECT
      c.phone,
      c.name,
      c.email,
      c.birth_date,
      c.gender,
      c.created_at,
      COUNT(o.id) AS orders,
      COALESCE(SUM(i.total), 0) AS revenue,
      MAX(o.date) AS last_order_at
    FROM customers c
    LEFT JOIN orders o ON o.customer_id = c.phone AND o.tenant_id = c.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    WHERE c.tenant_id IN (?) AND c.is_member = 1 
    GROUP BY c.phone, c.name, c.email, c.birth_date, c.gender, c.created_at
    ORDER BY revenue DESC, c.created_at DESC
  `, [tenantIds]);

  return makeReport({
    reportId: "member-customers",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Members", value: rows.length, type: "number" },
      { label: "Member Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Member Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
    ],
    tables: [{
      title: "Member Customers",
      columns: [
        { key: "name", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "email", label: "Email" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "last_order_at", label: "Last Order", type: "datetime" },
        { key: "created_at", label: "Created", type: "datetime" },
      ],
      rows,
    }],
  });
};

const getOrderStatusReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("date", type, from, to);
  const rows = await query(conn, `
    SELECT
      status,
      payment_status,
      COUNT(*) AS orders
    FROM orders
    WHERE tenant_id IN (?) AND ${filter}
    GROUP BY status, payment_status
    ORDER BY status ASC, payment_status ASC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "order-status",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Completed", value: rows.filter((row) => row.status === "completed").reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Cancelled", value: rows.filter((row) => row.status === "cancelled").reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Pending Payment", value: rows.filter((row) => row.payment_status === "pending").reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
    ],
    tables: [{
      title: "Order Status",
      columns: [
        { key: "status", label: "Status" },
        { key: "payment_status", label: "Payment" },
        { key: "orders", label: "Orders", type: "number" },
      ],
      rows,
    }],
  });
};

const getKitchenPerformanceReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      oi.status,
      COUNT(*) AS item_lines,
      COALESCE(SUM(oi.quantity), 0) AS quantity,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS sales_value
    FROM order_items oi
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE oi.tenant_id IN (?) AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY oi.status
    ORDER BY item_lines DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "kitchen-performance",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Item Lines", value: rows.reduce((sum, row) => sum + money(row.item_lines), 0), type: "number" },
      { label: "Quantity", value: rows.reduce((sum, row) => sum + money(row.quantity), 0), type: "number" },
      { label: "Completed Qty", value: rows.filter((row) => row.status === "completed" || row.status === "delivered").reduce((sum, row) => sum + money(row.quantity), 0), type: "number" },
      { label: "Cancelled Qty", value: rows.filter((row) => row.status === "cancelled").reduce((sum, row) => sum + money(row.quantity), 0), type: "number" },
    ],
    tables: [{
      title: "Kitchen Item Status",
      columns: [
        { key: "status", label: "Status" },
        { key: "item_lines", label: "Lines", type: "number" },
        { key: "quantity", label: "Quantity", type: "number" },
        { key: "sales_value", label: "Sales Value", type: "money" },
      ],
      rows,
    }],
  });
};

const getTokenReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      o.tenant_id AS business_tenant_id,
      o.token_no,
      o.id AS order_id,
      o.date,
      COALESCE(o.delivery_type, '-') AS order_type,
      o.status,
      o.payment_status,
      COALESCE(c.name, o.customer_id, 'Walk-in') AS customer,
      COALESCE(i.total, 0) AS total
    FROM orders o
    LEFT JOIN customers c ON c.phone = o.customer_id AND c.tenant_id = o.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    WHERE o.tenant_id IN (?) AND o.token_no IS NOT NULL AND ${filter}
    ORDER BY o.date DESC, o.token_no DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "token-report",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Tokens", value: rows.length, type: "number" },
      { label: "Paid Tokens", value: rows.filter((row) => row.payment_status === "paid").length, type: "number" },
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.total), 0), type: "money" },
    ],
    tables: [{
      title: "Token Report",
      columns: [
        { key: "token_no", label: "Token" },
        { key: "order_id", label: "Order" },
        { key: "date", label: "Date", type: "datetime" },
        { key: "order_type", label: "Order Type" },
        { key: "customer", label: "Customer" },
        { key: "status", label: "Status" },
        { key: "payment_status", label: "Payment" },
        { key: "total", label: "Total", type: "money" },
      ],
      rows,
    }],
  });
};

const getQrOrderReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("qo.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      qo.id AS order_id,
      qo.date,
      COALESCE(qo.delivery_type, '-') AS order_type,
      COALESCE(st.table_title, '-') AS table_title,
      COALESCE(c.name, qo.customer_id, 'Walk-in') AS customer,
      qo.status,
      qo.payment_status,
      COUNT(qoi.id) AS item_lines,
      COALESCE(SUM(qoi.quantity), 0) AS quantity,
      COALESCE(SUM(qoi.price * qoi.quantity), 0) AS estimated_total
    FROM qr_orders qo
    LEFT JOIN qr_order_items qoi ON qoi.order_id = qo.id AND qoi.tenant_id = qo.tenant_id
    LEFT JOIN customers c ON c.phone = qo.customer_id AND c.tenant_id = qo.tenant_id
    LEFT JOIN store_tables st ON st.id = qo.table_id AND st.tenant_id = qo.tenant_id
    WHERE qo.tenant_id IN (?) AND ${filter}
    GROUP BY qo.id, qo.date, qo.delivery_type, st.table_title, c.name, qo.customer_id, qo.status, qo.payment_status
    ORDER BY qo.date DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "qr-order-report",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "QR Orders", value: rows.length, type: "number" },
      { label: "Quantity", value: rows.reduce((sum, row) => sum + money(row.quantity), 0), type: "number" },
      { label: "Estimated Total", value: rows.reduce((sum, row) => sum + money(row.estimated_total), 0), type: "money" },
    ],
    tables: [{
      title: "QR Orders",
      columns: [
        { key: "order_id", label: "Order" },
        { key: "date", label: "Date", type: "datetime" },
        { key: "order_type", label: "Order Type" },
        { key: "table_title", label: "Table" },
        { key: "customer", label: "Customer" },
        { key: "status", label: "Status" },
        { key: "payment_status", label: "Payment" },
        { key: "quantity", label: "Qty", type: "number" },
        { key: "estimated_total", label: "Estimated Total", type: "money" },
      ],
      rows,
    }],
  });
};

const getTableTurnoverReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(st.table_title, 'No table') AS table_title,
      COALESCE(st.floor, '-') AS floor,
      COALESCE(st.seating_capacity, 0) AS seating_capacity,
      COUNT(o.id) AS orders,
      COUNT(DISTINCT DATE(o.date)) AS active_days,
      COALESCE(SUM(i.total), 0) AS revenue,
      COALESCE(AVG(i.total), 0) AS average_order_value
    FROM orders o
    LEFT JOIN store_tables st ON st.id = o.table_id AND st.tenant_id = o.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    WHERE o.tenant_id IN (?) AND ${filter}
    GROUP BY st.id, st.table_title, st.floor, st.seating_capacity
    ORDER BY orders DESC, revenue DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "table-turnover",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Table Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Tables", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Table Turnover",
      columns: [
        { key: "table_title", label: "Table" },
        { key: "floor", label: "Floor" },
        { key: "seating_capacity", label: "Seats", type: "number" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "active_days", label: "Active Days", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "average_order_value", label: "AOV", type: "money" },
      ],
      rows,
    }],
  });
};

const getStaffCreatedOrdersReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("o.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(o.created_by, 'Unassigned') AS username,
      COALESCE(u.name, o.created_by, 'Unassigned') AS staff_name,
      COUNT(o.id) AS orders,
      SUM(CASE WHEN o.status = 'completed' THEN 1 ELSE 0 END) AS completed_orders,
      SUM(CASE WHEN o.status = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_orders,
      SUM(CASE WHEN o.payment_status = 'paid' THEN 1 ELSE 0 END) AS paid_orders,
      COALESCE(SUM(i.total), 0) AS revenue,
      COALESCE(AVG(i.total), 0) AS average_order_value
    FROM orders o
    LEFT JOIN users u ON u.username = o.created_by AND u.tenant_id = o.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id AND ${nonVoidInvoiceFilter()}
    WHERE o.tenant_id IN (?) AND ${filter}
    GROUP BY o.created_by, u.name
    ORDER BY orders DESC, revenue DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "staff-created-orders",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Staff", value: rows.length, type: "number" },
      { label: "Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Paid Orders", value: rows.reduce((sum, row) => sum + money(row.paid_orders), 0), type: "number" },
    ],
    tables: [{
      title: "Staff Created Orders",
      columns: [
        { key: "staff_name", label: "Staff" },
        { key: "username", label: "Username" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "completed_orders", label: "Completed", type: "number" },
        { key: "cancelled_orders", label: "Cancelled", type: "number" },
        { key: "paid_orders", label: "Paid", type: "number" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "average_order_value", label: "AOV", type: "money" },
      ],
      rows,
    }],
  });
};

const getInventoryRows = async (conn, tenantIds, where = "", params = []) => query(conn, `
  SELECT
    tenant_id AS business_tenant_id,
    id AS item_id,
    title,
    COALESCE(quantity, 0) AS quantity,
    unit,
    COALESCE(min_quantity_threshold, 0) AS min_quantity_threshold,
    COALESCE(status, CASE
      WHEN COALESCE(quantity, 0) <= 0 THEN 'out'
      WHEN COALESCE(quantity, 0) <= COALESCE(min_quantity_threshold, 0) THEN 'low'
      ELSE 'in'
    END) AS status,
    GREATEST(COALESCE(min_quantity_threshold, 0) - COALESCE(quantity, 0), 0) AS reorder_quantity,
    updated_at
  FROM inventory_items
  WHERE tenant_id IN (?) ${where}
  ORDER BY status ASC, title ASC
`, [tenantIds, ...params]);

const getInventorySummaryReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await getInventoryRows(conn, tenantIds);

  return makeReport({
    reportId: "inventory-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Inventory Items", value: rows.length, type: "number" },
      { label: "Low Stock", value: rows.filter((row) => row.status === "low").length, type: "number" },
      { label: "Out of Stock", value: rows.filter((row) => row.status === "out" || money(row.quantity) <= 0).length, type: "number" },
      { label: "Units Tracked", value: new Set(rows.map((row) => row.unit).filter(Boolean)).size, type: "number" },
    ],
    tables: [{
      title: "Inventory Summary",
      columns: [
        { key: "title", label: "Item" },
        { key: "quantity", label: "Quantity", type: "quantity" },
        { key: "unit", label: "Unit" },
        { key: "min_quantity_threshold", label: "Minimum", type: "quantity" },
        { key: "reorder_quantity", label: "Reorder Qty", type: "quantity" },
        { key: "status", label: "Status" },
        { key: "updated_at", label: "Updated", type: "datetime" },
      ],
      rows,
    }],
  });
};

const getLowStockReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await getInventoryRows(conn, tenantIds, "AND COALESCE(quantity, 0) <= COALESCE(min_quantity_threshold, 0)");

  return makeReport({
    reportId: "low-stock",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Low Stock Items", value: rows.length, type: "number" },
      { label: "Out of Stock", value: rows.filter((row) => money(row.quantity) <= 0).length, type: "number" },
      { label: "Reorder Units", value: rows.reduce((sum, row) => sum + money(row.reorder_quantity), 0), type: "quantity" },
    ],
    tables: [{
      title: "Low Stock",
      columns: [
        { key: "title", label: "Item" },
        { key: "quantity", label: "Quantity", type: "quantity" },
        { key: "unit", label: "Unit" },
        { key: "min_quantity_threshold", label: "Minimum", type: "quantity" },
        { key: "reorder_quantity", label: "Reorder Qty", type: "quantity" },
        { key: "status", label: "Status" },
      ],
      rows,
    }],
  });
};

const getStockMovementsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("il.created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      il.tenant_id AS business_tenant_id,
      il.id AS movement_id,
      il.created_at,
      ii.title AS item,
      ii.unit,
      il.type AS movement_type,
      COALESCE(il.quantity_change, 0) AS quantity_change,
      COALESCE(il.previous_quantity, 0) AS previous_quantity,
      COALESCE(il.new_quantity, 0) AS new_quantity,
      COALESCE(u.name, il.created_by, '-') AS staff,
      COALESCE(il.note, '') AS note
    FROM inventory_logs il
    INNER JOIN inventory_items ii ON ii.id = il.inventory_item_id AND ii.tenant_id = il.tenant_id
    LEFT JOIN users u ON u.username = il.created_by AND u.tenant_id = il.tenant_id
    WHERE il.tenant_id IN (?) AND ${filter}
    ORDER BY il.created_at DESC, il.id DESC
    LIMIT 1000
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "stock-movements",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Movements", value: rows.length, type: "number" },
      { label: "Stock In", value: rows.filter((row) => row.movement_type === "IN").reduce((sum, row) => sum + money(row.quantity_change), 0), type: "quantity" },
      { label: "Stock Out", value: rows.filter((row) => row.movement_type === "OUT").reduce((sum, row) => sum + money(row.quantity_change), 0), type: "quantity" },
      { label: "Wastage", value: rows.filter((row) => row.movement_type === "WASTAGE").reduce((sum, row) => sum + money(row.quantity_change), 0), type: "quantity" },
    ],
    tables: [{
      title: "Stock Movements",
      columns: [
        { key: "created_at", label: "Date", type: "datetime" },
        { key: "item", label: "Item" },
        { key: "movement_type", label: "Type" },
        { key: "quantity_change", label: "Change", type: "quantity" },
        { key: "previous_quantity", label: "Previous", type: "quantity" },
        { key: "new_quantity", label: "New", type: "quantity" },
        { key: "unit", label: "Unit" },
        { key: "staff", label: "Staff" },
        { key: "note", label: "Note" },
      ],
      rows,
    }],
  });
};

const getWastageReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("il.created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      ii.title AS item,
      ii.unit,
      COUNT(il.id) AS movement_count,
      COALESCE(SUM(il.quantity_change), 0) AS wasted_quantity,
      MAX(il.created_at) AS last_wasted_at,
      COALESCE(MAX(il.note), '') AS last_note
    FROM inventory_logs il
    INNER JOIN inventory_items ii ON ii.id = il.inventory_item_id AND ii.tenant_id = il.tenant_id
    WHERE il.tenant_id IN (?) AND il.type = 'WASTAGE' AND ${filter}
    GROUP BY ii.id, ii.title, ii.unit
    ORDER BY wasted_quantity DESC, movement_count DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "wastage",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Wastage Items", value: rows.length, type: "number" },
      { label: "Wastage Quantity", value: rows.reduce((sum, row) => sum + money(row.wasted_quantity), 0), type: "quantity" },
      { label: "Movements", value: rows.reduce((sum, row) => sum + money(row.movement_count), 0), type: "number" },
    ],
    tables: [{
      title: "Wastage",
      columns: [
        { key: "item", label: "Item" },
        { key: "wasted_quantity", label: "Wasted Qty", type: "quantity" },
        { key: "unit", label: "Unit" },
        { key: "movement_count", label: "Movements", type: "number" },
        { key: "last_wasted_at", label: "Last Wasted", type: "datetime" },
        { key: "last_note", label: "Last Note" },
      ],
      rows,
    }],
  });
};

const getRecipeUsageReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      ii.title AS inventory_item,
      ii.unit,
      COALESCE(mi.title, 'Deleted item') AS menu_item,
      COALESCE(miv.title, CASE WHEN mir.variant_id = 0 THEN 'Base item' ELSE 'Variant #' END) AS variant,
      COALESCE(mia.title, CASE WHEN mir.addon_id = 0 THEN '-' ELSE 'Addon #' END) AS addon,
      COALESCE(mir.quantity, 0) AS recipe_quantity,
      COALESCE(SUM(oi.quantity), 0) AS sold_quantity,
      COALESCE(SUM(oi.quantity * mir.quantity), 0) AS estimated_usage
    FROM menu_item_recipes mir
    INNER JOIN inventory_items ii ON ii.id = mir.inventory_item_id AND ii.tenant_id = mir.tenant_id
    LEFT JOIN menu_items mi ON mi.id = mir.menu_item_id AND mi.tenant_id = mir.tenant_id
    LEFT JOIN menu_item_variants miv ON miv.id = mir.variant_id AND miv.item_id = mir.menu_item_id AND miv.tenant_id = mir.tenant_id
    LEFT JOIN menu_item_addons mia ON mia.id = mir.addon_id AND mia.item_id = mir.menu_item_id AND mia.tenant_id = mir.tenant_id
    LEFT JOIN order_items oi ON oi.item_id = mir.menu_item_id
      AND oi.tenant_id = mir.tenant_id
      AND oi.status <> 'cancelled'
      AND (mir.variant_id = 0 OR COALESCE(oi.variant_id, 0) = mir.variant_id)
      AND mir.addon_id = 0
      AND ${filter}
    WHERE mir.tenant_id IN (?)
    GROUP BY ii.id, ii.title, ii.unit, mi.id, mi.title, miv.id, miv.title, mia.id, mia.title, mir.variant_id, mir.addon_id, mir.quantity
    ORDER BY estimated_usage DESC, inventory_item ASC
  `, [...params, tenantIds]);

  return makeReport({
    reportId: "recipe-usage",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Recipe Lines", value: rows.length, type: "number" },
      { label: "Estimated Usage", value: rows.reduce((sum, row) => sum + money(row.estimated_usage), 0), type: "quantity" },
      { label: "Items Sold", value: rows.reduce((sum, row) => sum + money(row.sold_quantity), 0), type: "number" },
    ],
    tables: [{
      title: "Recipe Usage Estimate",
      columns: [
        { key: "inventory_item", label: "Inventory Item" },
        { key: "menu_item", label: "Menu Item" },
        { key: "variant", label: "Variant" },
        { key: "addon", label: "Addon" },
        { key: "recipe_quantity", label: "Recipe Qty", type: "quantity" },
        { key: "sold_quantity", label: "Sold Qty", type: "number" },
        { key: "estimated_usage", label: "Estimated Usage", type: "quantity" },
        { key: "unit", label: "Unit" },
      ],
      rows,
    }],
  });
};

const getStockReorderReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const rows = await getInventoryRows(conn, tenantIds, "AND COALESCE(quantity, 0) <= COALESCE(min_quantity_threshold, 0)");

  return makeReport({
    reportId: "stock-reorder",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Reorder Items", value: rows.length, type: "number" },
      { label: "Suggested Quantity", value: rows.reduce((sum, row) => sum + money(row.reorder_quantity), 0), type: "quantity" },
      { label: "Out of Stock", value: rows.filter((row) => money(row.quantity) <= 0).length, type: "number" },
    ],
    tables: [{
      title: "Reorder List",
      columns: [
        { key: "title", label: "Item" },
        { key: "quantity", label: "Current", type: "quantity" },
        { key: "min_quantity_threshold", label: "Minimum", type: "quantity" },
        { key: "reorder_quantity", label: "Suggested Qty", type: "quantity" },
        { key: "unit", label: "Unit" },
        { key: "status", label: "Status" },
      ],
      rows,
    }],
  });
};

const getTaxSummaryReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("created_at", type, from, to);
  // Void invoices never count toward tax collected.
  const rows = await query(conn, `
    SELECT
      DATE(created_at) AS date,
      COUNT(*) AS invoices,
      COALESCE(SUM(sub_total), 0) AS taxable_sales,
      COALESCE(SUM(tax_total), 0) AS tax_total,
      COALESCE(SUM(total), 0) AS revenue
    FROM invoices
    WHERE tenant_id IN (?) AND ${filter}  AND ${nonVoidInvoiceFilter("")}
    GROUP BY DATE(created_at)
    ORDER BY date DESC
  `, [tenantIds, ...params]);

  const taxSetupRows = await query(conn, `
    SELECT
      tenant_id AS business_tenant_id,
      title,
      COALESCE(rate, 0) AS rate,
      type
    FROM taxes
    WHERE tenant_id IN (?)
    ORDER BY title ASC
  `, [tenantIds]);

  return makeReport({
    reportId: "tax-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Tax Collected", value: rows.reduce((sum, row) => sum + money(row.tax_total), 0), type: "money" },
      { label: "Taxable Sales", value: rows.reduce((sum, row) => sum + money(row.taxable_sales), 0), type: "money" },
      { label: "Invoices", value: rows.reduce((sum, row) => sum + money(row.invoices), 0), type: "number" },
      { label: "Tax Rules", value: taxSetupRows.length, type: "number" },
    ],
    tables: [
      {
        title: "Tax by Date",
        columns: [
          { key: "date", label: "Date", type: "date" },
          { key: "invoices", label: "Invoices", type: "number" },
          { key: "taxable_sales", label: "Taxable Sales", type: "money" },
          { key: "tax_total", label: "Tax", type: "money" },
          { key: "revenue", label: "Revenue", type: "money" },
        ],
        rows,
      },
      {
        title: "Tax Setup",
        columns: [
          { key: "title", label: "Tax" },
          { key: "rate", label: "Rate", type: "number" },
          { key: "type", label: "Type" },
        ],
        rows: taxSetupRows,
      },
    ],
    charts: [{ type: "line", title: "Tax Trend", data: [...rows].reverse() }],
  });
};

const getTaxByItemReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("oi.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(mi.title, 'Deleted item') AS item,
      COALESCE(c.title, 'Uncategorized') AS category,
      COALESCE(t.title, 'No tax') AS tax,
      COALESCE(t.rate, 0) AS tax_rate,
      COALESCE(t.type, 'other') AS tax_type,
      COALESCE(SUM(oi.quantity), 0) AS quantity_sold,
      COALESCE(SUM(oi.price * oi.quantity), 0) AS item_sales,
      COALESCE(SUM(CASE
        WHEN t.type = 'inclusive' AND COALESCE(t.rate, 0) > 0 THEN (oi.price * oi.quantity) - ((oi.price * oi.quantity) / (1 + (t.rate / 100)))
        WHEN t.type = 'exclusive' THEN (oi.price * oi.quantity) * (t.rate / 100)
        ELSE 0
      END), 0) AS estimated_tax
    FROM order_items oi
    LEFT JOIN menu_items mi ON mi.id = oi.item_id AND mi.tenant_id = oi.tenant_id
    LEFT JOIN categories c ON c.id = mi.category AND c.tenant_id = mi.tenant_id
    LEFT JOIN taxes t ON t.id = mi.tax_id AND t.tenant_id = mi.tenant_id
    LEFT JOIN orders o ON o.id = oi.order_id AND o.tenant_id = oi.tenant_id
    LEFT JOIN invoices i ON i.id = o.invoice_id AND i.tenant_id = o.tenant_id
    WHERE oi.tenant_id IN (?) AND oi.status <> 'cancelled' AND ${filter}
      AND (o.invoice_id IS NULL OR (${nonVoidInvoiceFilter()}))
    GROUP BY mi.id, mi.title, c.title, t.id, t.title, t.rate, t.type
    ORDER BY estimated_tax DESC, item_sales DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "tax-by-item",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Estimated Tax", value: rows.reduce((sum, row) => sum + money(row.estimated_tax), 0), type: "money" },
      { label: "Item Sales", value: rows.reduce((sum, row) => sum + money(row.item_sales), 0), type: "money" },
      { label: "Items", value: rows.length, type: "number" },
    ],
    tables: [{
      title: "Tax by Item",
      columns: [
        { key: "item", label: "Item" },
        { key: "category", label: "Category" },
        { key: "tax", label: "Tax" },
        { key: "tax_rate", label: "Rate", type: "number" },
        { key: "tax_type", label: "Type" },
        { key: "quantity_sold", label: "Qty", type: "number" },
        { key: "item_sales", label: "Item Sales", type: "money" },
        { key: "estimated_tax", label: "Estimated Tax", type: "money" },
      ],
      rows,
    }],
  });
};

const getDiscountSummaryReport = async (conn, type, from, to, tenantId, currency, store) => {
  const { filter, params } = getFilterCondition("created_at", type, from, to);

  const [rows, detailRows] = await Promise.all([
    query(conn, `
      SELECT
        DATE(created_at) AS date,
        COUNT(*) AS invoices,
        COUNT(CASE WHEN discount_type IS NOT NULL AND discount_total > 0 THEN 1 END) AS discounted_invoices,
        COALESCE(SUM(sub_total), 0) AS net_sales,
        COALESCE(SUM(CASE WHEN discount_type = 'fixed' THEN discount_total ELSE 0 END), 0) AS fixed_discount_total,
        COALESCE(SUM(CASE WHEN discount_type = 'percentage' THEN discount_total ELSE 0 END), 0) AS percentage_discount_total,
        COALESCE(SUM(CASE WHEN discount_type IS NOT NULL THEN discount_total ELSE 0 END), 0) AS discount_total,
        COALESCE(SUM(total), 0) AS revenue
      FROM invoices
      WHERE tenant_id = ? AND ${filter}
      GROUP BY DATE(created_at)
      ORDER BY date DESC
    `, [tenantId, ...params]),
    query(conn, `
      SELECT
        id AS invoice_id,
        DATE(created_at) AS date,
        sub_total,
        discount_type,
        discount_value,
        discount_total,
        total
      FROM invoices
      WHERE tenant_id = ? AND discount_type IS NOT NULL AND ${filter}
      ORDER BY created_at DESC
    `, [tenantId, ...params])
  ]);

  const totalDiscount = rows.reduce((sum, row) => sum + money(row.discount_total), 0);
  const discountedInvoicesCount = rows.reduce((sum, row) => sum + money(row.discounted_invoices), 0);
  const totalSubtotal = rows.reduce((sum, row) => sum + money(row.net_sales), 0);
  const avgDiscount = discountedInvoicesCount > 0 ? totalDiscount / discountedInvoicesCount : 0;

  return makeReport({
    reportId: "discount-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Total Discount", value: totalDiscount, type: "money" },
      { label: "Discounted Invoices", value: discountedInvoicesCount, type: "number" },
      { label: "Average Discount / Order", value: avgDiscount, type: "money" },
      { label: "Sales Subtotal", value: totalSubtotal, type: "money" },
    ],
    tables: [
      {
        title: "Discount Summary by Date",
        columns: [
          { key: "date", label: "Date", type: "date" },
          { key: "invoices", label: "Total Invoices", type: "number" },
          { key: "discounted_invoices", label: "Discounted Invoices", type: "number" },
          { key: "net_sales", label: "Subtotal", type: "money" },
          { key: "fixed_discount_total", label: "Fixed Discount", type: "money" },
          { key: "percentage_discount_total", label: "Percentage Discount", type: "money" },
          { key: "discount_total", label: "Total Discount", type: "money" },
          { key: "revenue", label: "Revenue", type: "money" },
        ],
        rows,
      },
      {
        title: "Discounted Invoices Ledger",
        columns: [
          { key: "invoice_id", label: "Invoice #", type: "number" },
          { key: "date", label: "Date", type: "date" },
          { key: "sub_total", label: "Subtotal", type: "money" },
          { key: "discount_type", label: "Type" },
          { key: "discount_value", label: "Discount Value", type: "number" },
          { key: "discount_total", label: "Discount Amount", type: "money" },
          { key: "total", label: "Net Total", type: "money" },
        ],
        rows: detailRows,
      }
    ],
    charts: [
      { type: "line", title: "Discount Trend", data: [...rows].reverse() }
    ],
  });
};

// const getDiscountSummaryReport = async (conn, type, from, to, tenantId, currency, store) => {
//   const { filter, params } = getFilterCondition("created_at", type, from, to);

//   const [rows, detailRows] = await Promise.all([
//     query(conn, `
//       SELECT
//         DATE(created_at) AS date,
//         COUNT(*) AS invoices,
//         COUNT(CASE WHEN discount_type IS NOT NULL AND discount_total > 0 THEN 1 END) AS discounted_invoices,
//         COALESCE(SUM(sub_total), 0) AS net_sales,
//         COALESCE(SUM(CASE WHEN discount_type = 'fixed' THEN discount_total ELSE 0 END), 0) AS fixed_discount_total,
//         COALESCE(SUM(CASE WHEN discount_type = 'percentage' THEN discount_total ELSE 0 END), 0) AS percentage_discount_total,
//         COALESCE(SUM(CASE WHEN discount_type IS NOT NULL THEN discount_total ELSE 0 END), 0) AS discount_total,
//         COALESCE(SUM(total), 0) AS revenue
//       FROM invoices
//       WHERE tenant_id = ? AND ${filter}
//       GROUP BY DATE(created_at)
//       ORDER BY date DESC
//     `, [tenantId, ...params]),
//     query(conn, `
//       SELECT
//         id AS invoice_id,
//         DATE(created_at) AS date,
//         sub_total,
//         discount_type,
//         discount_value,
//         discount_total,
//         total
//       FROM invoices
//       WHERE tenant_id = ? AND discount_type IS NOT NULL AND ${filter}
//       ORDER BY created_at DESC
//     `, [tenantId, ...params])
//   ]);

//   const totalDiscount = rows.reduce((sum, row) => sum + money(row.discount_total), 0);
//   const discountedInvoicesCount = rows.reduce((sum, row) => sum + money(row.discounted_invoices), 0);
//   const totalSubtotal = rows.reduce((sum, row) => sum + money(row.net_sales), 0);
//   const avgDiscount = discountedInvoicesCount > 0 ? totalDiscount / discountedInvoicesCount : 0;

//   return makeReport({
//     reportId: "discount-summary",
//     currency,
//     store,
//     type,
//     from,
//     to,
//     summary: [
//       { label: "Total Discount", value: totalDiscount, type: "money" },
//       { label: "Discounted Invoices", value: discountedInvoicesCount, type: "number" },
//       { label: "Average Discount / Order", value: avgDiscount, type: "money" },
//       { label: "Sales Subtotal", value: totalSubtotal, type: "money" },
//     ],
//     tables: [
//       {
//         title: "Discount Summary by Date",
//         columns: [
//           { key: "date", label: "Date", type: "date" },
//           { key: "invoices", label: "Total Invoices", type: "number" },
//           { key: "discounted_invoices", label: "Discounted Invoices", type: "number" },
//           { key: "net_sales", label: "Subtotal", type: "money" },
//           { key: "fixed_discount_total", label: "Fixed Discount", type: "money" },
//           { key: "percentage_discount_total", label: "Percentage Discount", type: "money" },
//           { key: "discount_total", label: "Total Discount", type: "money" },
//           { key: "revenue", label: "Revenue", type: "money" },
//         ],
//         rows,
//       },
//       {
//         title: "Discounted Invoices Ledger",
//         columns: [
//           { key: "invoice_id", label: "Invoice #", type: "number" },
//           { key: "date", label: "Date", type: "date" },
//           { key: "sub_total", label: "Subtotal", type: "money" },
//           { key: "discount_type", label: "Type" },
//           { key: "discount_value", label: "Discount Value", type: "number" },
//           { key: "discount_total", label: "Discount Amount", type: "money" },
//           { key: "total", label: "Net Total", type: "money" },
//         ],
//         rows: detailRows,
//       }
//     ],
//     charts: [
//       { type: "line", title: "Discount Trend", data: [...rows].reverse() }
//     ],
//   });
// };

const getServiceChargeReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      DATE(created_at) AS date,
      COUNT(*) AS invoices,
      COALESCE(SUM(sub_total), 0) AS net_sales,
      COALESCE(SUM(service_charge_total), 0) AS service_charge_total,
      COALESCE(SUM(total), 0) AS revenue
    FROM invoices
    WHERE tenant_id IN (?) AND ${filter} AND ${nonVoidInvoiceFilter("")}
    GROUP BY DATE(created_at)
    ORDER BY date DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "service-charge",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Service Charge", value: rows.reduce((sum, row) => sum + money(row.service_charge_total), 0), type: "money" },
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Invoices", value: rows.reduce((sum, row) => sum + money(row.invoices), 0), type: "number" },
    ],
    tables: [{
      title: "Service Charge by Date",
      columns: [
        { key: "date", label: "Date", type: "date" },
        { key: "invoices", label: "Invoices", type: "number" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "service_charge_total", label: "Service Charge", type: "money" },
        { key: "revenue", label: "Revenue", type: "money" },
      ],
      rows,
    }],
    charts: [{ type: "line", title: "Service Charge Trend", data: [...rows].reverse() }],
  });
};

const getDailyCloseReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const invoiceFilter = getFilterCondition("created_at", type, from, to);
  const orderFilter = getFilterCondition("date", type, from, to);
  const paymentFilter = getFilterCondition("i.created_at", type, from, to);

  const [invoiceRows, orderRows, paymentRows] = await Promise.all([
    query(conn, `
      SELECT
        DATE(created_at) AS date,
        COUNT(*) AS invoices,
        COALESCE(SUM(sub_total), 0) AS net_sales,
        COALESCE(SUM(tax_total), 0) AS tax_total,
        COALESCE(SUM(service_charge_total), 0) AS service_charge_total,
        COALESCE(SUM(discount_total), 0) AS discount_total,
        COALESCE(SUM(total), 0) AS revenue
      FROM invoices
      WHERE tenant_id IN (?) AND ${invoiceFilter.filter}  AND ${nonVoidInvoiceFilter("")}
      GROUP BY DATE(created_at)
    `, [tenantIds, ...invoiceFilter.params]),
    query(conn, `
      SELECT
        DATE(date) AS date,
        COUNT(*) AS orders,
        SUM(CASE WHEN payment_status = 'pending' THEN 1 ELSE 0 END) AS unpaid_orders,
        SUM(CASE WHEN status = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_orders
      FROM orders
      WHERE tenant_id IN (?) AND ${orderFilter.filter}
      GROUP BY DATE(date)
    `, [tenantIds, ...orderFilter.params]),
    query(conn, `
      SELECT
        DATE(i.created_at) AS date,
        COALESCE(pt.title, 'Unassigned') AS payment_type,
        COALESCE(SUM(i.total), 0) AS total
      FROM invoices i
      LEFT JOIN payment_types pt ON pt.id = i.payment_type_id AND pt.tenant_id = i.tenant_id
      WHERE i.tenant_id IN (?) AND ${paymentFilter.filter} AND ${nonVoidInvoiceFilter()}
      GROUP BY DATE(i.created_at), i.payment_type_id, pt.title
    `, [tenantIds, ...paymentFilter.params]),
  ]);

  const rowsByDate = new Map();
  invoiceRows.forEach((row) => rowsByDate.set(String(row.date), { ...row, orders: 0, unpaid_orders: 0, cancelled_orders: 0, payment_mix: "" }));
  orderRows.forEach((row) => {
    const key = String(row.date);
    rowsByDate.set(key, { ...(rowsByDate.get(key) || { date: row.date, invoices: 0, net_sales: 0, tax_total: 0, service_charge_total: 0, revenue: 0 }), ...row });
  });
  paymentRows.forEach((row) => {
    const key = String(row.date);
    const current = rowsByDate.get(key) || { date: row.date, invoices: 0, net_sales: 0, tax_total: 0, service_charge_total: 0, revenue: 0, orders: 0, unpaid_orders: 0, cancelled_orders: 0, payment_mix: "" };
    current.payment_mix = [current.payment_mix, `${row.payment_type}: ${money(row.total).toFixed(2)}`].filter(Boolean).join(" | ");
    rowsByDate.set(key, current);
  });

  const rows = [...rowsByDate.values()].sort((a, b) => String(b.date).localeCompare(String(a.date)));

  return makeReport({
    reportId: "daily-close",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Revenue", value: rows.reduce((sum, row) => sum + money(row.revenue), 0), type: "money" },
      { label: "Orders", value: rows.reduce((sum, row) => sum + money(row.orders), 0), type: "number" },
      { label: "Tax", value: rows.reduce((sum, row) => sum + money(row.tax_total), 0), type: "money" },
      { label: "Service Charge", value: rows.reduce((sum, row) => sum + money(row.service_charge_total), 0), type: "money" },
      {label:"Discount",value:rows.reduce((sum, row) => sum + money(row.discount_total), 0), type: "money" },
    ],
    tables: [{
      title: "Daily Close",
      columns: [
        { key: "date", label: "Date", type: "date" },
        { key: "orders", label: "Orders", type: "number" },
        { key: "invoices", label: "Invoices", type: "number" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "tax_total", label: "Tax", type: "money" },
        { key: "service_charge_total", label: "Service Charge", type: "money" },
        { key: "discount_total", label: "Discount", type: "money" },
        { key: "revenue", label: "Revenue", type: "money" },
        { key: "unpaid_orders", label: "Unpaid", type: "number" },
        { key: "cancelled_orders", label: "Cancelled", type: "number" },
        { key: "payment_mix", label: "Payment Mix" },
      ],
      rows,
    }],
  });
};

const getInvoiceRegisterReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("i.created_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      i.tenant_id AS business_tenant_id,
      i.id AS invoice_id,
      i.created_at,
      i.status,
      COALESCE(pt.title, 'Unassigned') AS payment_type,
      COALESCE(u.name, i.created_by, '-') AS staff,
      COALESCE(i.sub_total, 0) AS net_sales,
      COALESCE(i.tax_total, 0) AS tax_total,
      COALESCE(i.service_charge_total, 0) AS service_charge_total,
      COALESCE(i.discount_total,0) AS discount_total,
      COALESCE(i.total, 0) AS total
    FROM invoices i
    LEFT JOIN payment_types pt ON pt.id = i.payment_type_id AND pt.tenant_id = i.tenant_id
    LEFT JOIN users u ON u.username = i.created_by AND u.tenant_id = i.tenant_id
    WHERE i.tenant_id IN (?) AND ${filter}
    ORDER BY i.created_at DESC, i.id DESC
    LIMIT 2000
  `, [tenantIds, ...params]);

  // VOID invoices stay visible here for audit but must not count toward revenue.
  const nonVoidRows = rows.filter((row) => row.status !== "VOID");

  return makeReport({
    reportId: "invoice-register",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Invoices", value: rows.length, type: "number" },
      { label: "Revenue", value: nonVoidRows.reduce((sum, row) => sum + money(row.total), 0), type: "money" },
      { label: "Tax", value: nonVoidRows.reduce((sum, row) => sum + money(row.tax_total), 0), type: "money" },
      { label: "Service Charge", value: nonVoidRows.reduce((sum, row) => sum + money(row.service_charge_total), 0), type: "money" },
      {label:"Discount",value: nonVoidRows.reduce((sum,row)=>sum+money(row.discount_total),0),type:"money"},
    ],
    tables: [{
      title: "Invoice Register",
      columns: [
        { key: "invoice_id", label: "Invoice" },
        { key: "created_at", label: "Created", type: "datetime" },
        { key: "status", label: "Status" },
        { key: "payment_type", label: "Payment" },
        { key: "staff", label: "Staff" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "tax_total", label: "Tax", type: "money" },
        { key: "service_charge_total", label: "Service", type: "money" },
        {key:"discount_total",label:"Discount",type:"money"},
        { key: "total", label: "Total", type: "money" },
      ],
      rows,
    }],
  });
};

const getReservationSummaryReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("r.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(r.status, 'Unassigned') AS status,
      COALESCE(st.table_title, '-') AS table_title,
      COUNT(r.id) AS reservations,
      COALESCE(SUM(r.people_count), 0) AS guests,
      MIN(r.date) AS first_reservation,
      MAX(r.date) AS last_reservation
    FROM reservations r
    LEFT JOIN store_tables st ON st.id = r.table_id AND st.tenant_id = r.tenant_id
    WHERE r.tenant_id IN (?) AND ${filter}
    GROUP BY COALESCE(r.status, 'Unassigned'), st.id, st.table_title
    ORDER BY reservations DESC, guests DESC
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "reservation-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Reservations", value: rows.reduce((sum, row) => sum + money(row.reservations), 0), type: "number" },
      { label: "Guests", value: rows.reduce((sum, row) => sum + money(row.guests), 0), type: "number" },
      { label: "Statuses", value: new Set(rows.map((row) => row.status)).size, type: "number" },
    ],
    tables: [{
      title: "Reservation Summary",
      columns: [
        { key: "status", label: "Status" },
        { key: "table_title", label: "Table" },
        { key: "reservations", label: "Reservations", type: "number" },
        { key: "guests", label: "Guests", type: "number" },
        { key: "first_reservation", label: "First", type: "datetime" },
        { key: "last_reservation", label: "Last", type: "datetime" },
      ],
      rows,
    }],
  });
};

const getUpcomingReservationsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("r.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      r.tenant_id AS business_tenant_id,
      r.id AS reservation_id,
      r.date,
      COALESCE(c.name, r.customer_id, 'Walk-in') AS customer,
      r.customer_id AS phone,
      COALESCE(st.table_title, '-') AS table_title,
      COALESCE(r.people_count, 0) AS people_count,
      COALESCE(r.status, '-') AS status,
      COALESCE(r.notes, '') AS notes,
      r.unique_code
    FROM reservations r
    LEFT JOIN customers c ON c.phone = r.customer_id AND c.tenant_id = r.tenant_id
    LEFT JOIN store_tables st ON st.id = r.table_id AND st.tenant_id = r.tenant_id
    WHERE r.tenant_id IN (?) AND r.date >= NOW() AND ${filter}
    ORDER BY r.date ASC
    LIMIT 500
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "upcoming-reservations",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Upcoming", value: rows.length, type: "number" },
      { label: "Guests", value: rows.reduce((sum, row) => sum + money(row.people_count), 0), type: "number" },
      { label: "Tables", value: new Set(rows.map((row) => row.table_title).filter((value) => value && value !== "-")).size, type: "number" },
    ],
    tables: [{
      title: "Upcoming Reservations",
      columns: [
        { key: "date", label: "Date", type: "datetime" },
        { key: "customer", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "table_title", label: "Table" },
        { key: "people_count", label: "Guests", type: "number" },
        { key: "status", label: "Status" },
        { key: "unique_code", label: "Code" },
        { key: "notes", label: "Notes" },
      ],
      rows,
    }],
  });
};

const getReservationNoShowReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("r.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      r.tenant_id AS business_tenant_id,
      r.id AS reservation_id,
      r.date,
      COALESCE(c.name, r.customer_id, 'Walk-in') AS customer,
      r.customer_id AS phone,
      COALESCE(st.table_title, '-') AS table_title,
      COALESCE(r.people_count, 0) AS people_count,
      COALESCE(r.status, '-') AS status,
      COALESCE(r.notes, '') AS notes
    FROM reservations r
    LEFT JOIN customers c ON c.phone = r.customer_id AND c.tenant_id = r.tenant_id
    LEFT JOIN store_tables st ON st.id = r.table_id AND st.tenant_id = r.tenant_id
    WHERE r.tenant_id IN (?)
      AND r.date < NOW()
      AND ${filter}
      AND (
        LOWER(COALESCE(r.status, '')) IN ('no-show', 'no show', 'noshow')
        OR LOWER(COALESCE(r.status, '')) NOT IN ('completed', 'seated', 'arrived', 'checked-in', 'checked in', 'cancelled')
      )
    ORDER BY r.date DESC
    LIMIT 500
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "reservation-no-show",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Possible No-Shows", value: rows.length, type: "number" },
      { label: "Guests", value: rows.reduce((sum, row) => sum + money(row.people_count), 0), type: "number" },
      { label: "Explicit No-Show", value: rows.filter((row) => ["no-show", "no show", "noshow"].includes(String(row.status || "").toLowerCase())).length, type: "number" },
    ],
    tables: [{
      title: "Possible Reservation No-Shows",
      columns: [
        { key: "date", label: "Date", type: "datetime" },
        { key: "customer", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "table_title", label: "Table" },
        { key: "people_count", label: "Guests", type: "number" },
        { key: "status", label: "Status" },
        { key: "notes", label: "Notes" },
      ],
      rows,
    }],
  });
};

const getFeedbackSummaryReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("f.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      DATE(f.date) AS date,
      COUNT(f.id) AS feedback_count,
      COALESCE(AVG(f.average_rating), 0) AS average_rating,
      COALESCE(AVG(f.food_quality_rating), 0) AS food_quality_rating,
      COALESCE(AVG(f.service_rating), 0) AS service_rating,
      COALESCE(AVG(f.staff_behavior_rating), 0) AS staff_behavior_rating,
      COALESCE(AVG(f.ambiance_rating), 0) AS ambiance_rating,
      COALESCE(AVG(f.recommend_rating), 0) AS recommend_rating
    FROM feedbacks f
    WHERE f.tenant_id IN (?) AND ${filter}
    GROUP BY DATE(f.date)
    ORDER BY date DESC
  `, [tenantIds, ...params]);

  const totalFeedback = rows.reduce((sum, row) => sum + money(row.feedback_count), 0);
  const weightedAverage = (key) => totalFeedback ? rows.reduce((sum, row) => sum + money(row[key]) * money(row.feedback_count), 0) / totalFeedback : 0;

  return makeReport({
    reportId: "feedback-summary",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Feedback", value: totalFeedback, type: "number" },
      { label: "Average Rating", value: weightedAverage("average_rating"), type: "number" },
      { label: "Service", value: weightedAverage("service_rating"), type: "number" },
      { label: "Recommend", value: weightedAverage("recommend_rating"), type: "number" },
    ],
    tables: [{
      title: "Feedback Summary",
      columns: [
        { key: "date", label: "Date", type: "date" },
        { key: "feedback_count", label: "Feedback", type: "number" },
        { key: "average_rating", label: "Average", type: "number" },
        { key: "food_quality_rating", label: "Food", type: "number" },
        { key: "service_rating", label: "Service", type: "number" },
        { key: "staff_behavior_rating", label: "Staff", type: "number" },
        { key: "ambiance_rating", label: "Ambiance", type: "number" },
        { key: "recommend_rating", label: "Recommend", type: "number" },
      ],
      rows,
    }],
    charts: [{ type: "line", title: "Feedback Trend", data: [...rows].reverse() }],
  });
};

const getNegativeFeedbackReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("f.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      f.tenant_id AS business_tenant_id,
      f.id AS feedback_id,
      f.date,
      f.invoice_id,
      COALESCE(c.name, f.phone, 'Guest') AS customer,
      f.phone,
      COALESCE(f.average_rating, 0) AS average_rating,
      COALESCE(f.food_quality_rating, 0) AS food_quality_rating,
      COALESCE(f.service_rating, 0) AS service_rating,
      COALESCE(f.staff_behavior_rating, 0) AS staff_behavior_rating,
      COALESCE(f.ambiance_rating, 0) AS ambiance_rating,
      COALESCE(f.recommend_rating, 0) AS recommend_rating,
      COALESCE(f.remarks, '') AS remarks
    FROM feedbacks f
    LEFT JOIN customers c ON c.phone = f.phone AND c.tenant_id = f.tenant_id
    WHERE f.tenant_id IN (?)
      AND ${filter}
      AND (
        COALESCE(f.average_rating, 0) <= 3
        OR COALESCE(f.service_rating, 0) <= 3
        OR COALESCE(f.food_quality_rating, 0) <= 3
        OR COALESCE(f.recommend_rating, 0) <= 3
      )
    ORDER BY f.date DESC
    LIMIT 500
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "negative-feedback",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Negative Feedback", value: rows.length, type: "number" },
      { label: "Avg Rating", value: rows.length ? rows.reduce((sum, row) => sum + money(row.average_rating), 0) / rows.length : 0, type: "number" },
      { label: "With Remarks", value: rows.filter((row) => row.remarks).length, type: "number" },
    ],
    tables: [{
      title: "Negative Feedback",
      columns: [
        { key: "date", label: "Date", type: "datetime" },
        { key: "invoice_id", label: "Invoice" },
        { key: "customer", label: "Customer" },
        { key: "phone", label: "Phone" },
        { key: "average_rating", label: "Average", type: "number" },
        { key: "food_quality_rating", label: "Food", type: "number" },
        { key: "service_rating", label: "Service", type: "number" },
        { key: "recommend_rating", label: "Recommend", type: "number" },
        { key: "remarks", label: "Remarks" },
      ],
      rows,
    }],
  });
};

const getRecommendationScoreReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("f.date", type, from, to);
  const rows = await query(conn, `
    SELECT
      CASE
        WHEN COALESCE(f.recommend_rating, 0) >= 9 THEN 'Promoters'
        WHEN COALESCE(f.recommend_rating, 0) >= 7 THEN 'Passives'
        WHEN COALESCE(f.recommend_rating, 0) > 0 THEN 'Detractors'
        ELSE 'Unrated'
      END AS recommendation_group,
      COUNT(f.id) AS feedback_count,
      COALESCE(AVG(f.recommend_rating), 0) AS average_recommend_rating,
      COALESCE(AVG(f.average_rating), 0) AS average_rating
    FROM feedbacks f
    WHERE f.tenant_id IN (?) AND ${filter}
    GROUP BY recommendation_group
    ORDER BY average_recommend_rating DESC
  `, [tenantIds, ...params]);

  const total = rows.reduce((sum, row) => sum + money(row.feedback_count), 0);
  const promoters = rows.filter((row) => row.recommendation_group === "Promoters").reduce((sum, row) => sum + money(row.feedback_count), 0);
  const detractors = rows.filter((row) => row.recommendation_group === "Detractors").reduce((sum, row) => sum + money(row.feedback_count), 0);
  const score = total ? ((promoters - detractors) / total) * 100 : 0;

  return makeReport({
    reportId: "recommendation-score",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Recommendation Score", value: score, type: "number" },
      { label: "Feedback", value: total, type: "number" },
      { label: "Promoters", value: promoters, type: "number" },
      { label: "Detractors", value: detractors, type: "number" },
    ],
    tables: [{
      title: "Recommendation Score",
      columns: [
        { key: "recommendation_group", label: "Group" },
        { key: "feedback_count", label: "Feedback", type: "number" },
        { key: "average_recommend_rating", label: "Avg Recommend", type: "number" },
        { key: "average_rating", label: "Avg Rating", type: "number" },
      ],
      rows,
    }],
    charts: [{ type: "pie", title: "Recommendation Mix", data: rows }],
  });
};

/* ----------------------------- register / cash ---------------------------- */

const getRegisterSessionsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("s.opened_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      s.id AS session_id,
      s.z_number,
      r.name AS register_name,
      DATE_FORMAT(bd.business_date, '%Y-%m-%d') AS business_date,
      s.status,
      s.opened_by,
      s.opened_at,
      s.closed_by,
      s.closed_at,
      COALESCE(CAST(JSON_UNQUOTE(JSON_EXTRACT(s.summary, '$.sales.net_sales')) AS DECIMAL(14,2)), 0) AS net_sales,
      COALESCE(CAST(JSON_UNQUOTE(JSON_EXTRACT(s.summary, '$.sales.bill_count')) AS UNSIGNED), 0) AS bills,
      COALESCE(CAST(JSON_UNQUOTE(JSON_EXTRACT(s.summary, '$.cash.expected_base')) AS DECIMAL(14,2)), 0) AS expected_cash,
      COALESCE(s.variance_base, 0) AS variance,
      s.variance_approved_by
    FROM register_sessions s
    JOIN registers r ON r.id = s.register_id AND r.tenant_id = s.tenant_id
    LEFT JOIN business_days bd ON bd.id = s.business_day_id AND bd.tenant_id = s.tenant_id
    WHERE s.tenant_id IN (?) AND ${filter}
    ORDER BY s.opened_at DESC
  `, [tenantIds, ...params]);

  const closed = rows.filter((row) => row.status === "CLOSED");
  return makeReport({
    reportId: "register-sessions",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Sessions", value: rows.length, type: "number" },
      { label: "Still Open", value: rows.length - closed.length, type: "number" },
      { label: "Net Sales (closed)", value: closed.reduce((sum, row) => sum + money(row.net_sales), 0), type: "money" },
      { label: "Total Over / Short", value: closed.reduce((sum, row) => sum + money(row.variance), 0), type: "money" },
    ],
    tables: [{
      title: "Z Reports",
      columns: [
        { key: "z_number", label: "Z #" },
        { key: "register_name", label: "Register" },
        { key: "business_date", label: "Business Day", type: "date" },
        { key: "status", label: "Status" },
        { key: "opened_by", label: "Opened By" },
        { key: "opened_at", label: "Opened", type: "datetime" },
        { key: "closed_by", label: "Closed By" },
        { key: "closed_at", label: "Closed", type: "datetime" },
        { key: "bills", label: "Bills", type: "number" },
        { key: "net_sales", label: "Net Sales", type: "money" },
        { key: "expected_cash", label: "Expected Cash", type: "money" },
        { key: "variance", label: "Over / Short", type: "money" },
        { key: "variance_approved_by", label: "Approved By" },
      ],
      rows,
    }],
  });
};

const getCashVarianceReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("s.closed_at", type, from, to);
  const rows = await query(conn, `
    SELECT
      COALESCE(s.closed_by, s.opened_by) AS cashier,
      COUNT(*) AS sessions,
      SUM(CASE WHEN s.variance_base < 0 THEN 1 ELSE 0 END) AS short_sessions,
      SUM(CASE WHEN s.variance_base > 0 THEN 1 ELSE 0 END) AS over_sessions,
      COALESCE(SUM(CASE WHEN s.variance_base < 0 THEN s.variance_base ELSE 0 END), 0) AS total_short,
      COALESCE(SUM(CASE WHEN s.variance_base > 0 THEN s.variance_base ELSE 0 END), 0) AS total_over,
      COALESCE(SUM(s.variance_base), 0) AS net_variance,
      LEAST(COALESCE(MIN(s.variance_base), 0), 0) AS largest_short,
      SUM(CASE WHEN s.variance_approved_by IS NOT NULL AND s.variance_approved_by <> COALESCE(s.closed_by, '') THEN 1 ELSE 0 END) AS manager_approvals
    FROM register_sessions s
    WHERE s.tenant_id IN (?) AND s.status = 'CLOSED' AND ${filter}
    GROUP BY COALESCE(s.closed_by, s.opened_by)
    ORDER BY net_variance ASC
  `, [tenantIds, ...params]);

  const trend = await query(conn, `
    SELECT DATE(s.closed_at) AS date, COALESCE(SUM(s.variance_base), 0) AS net_variance, COUNT(*) AS sessions
    FROM register_sessions s
    WHERE s.tenant_id IN (?) AND s.status = 'CLOSED' AND ${filter}
    GROUP BY DATE(s.closed_at)
    ORDER BY date
  `, [tenantIds, ...params]);

  return makeReport({
    reportId: "cash-variance",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Closed Sessions", value: rows.reduce((sum, row) => sum + Number(row.sessions || 0), 0), type: "number" },
      { label: "Total Short", value: rows.reduce((sum, row) => sum + money(row.total_short), 0), type: "money" },
      { label: "Total Over", value: rows.reduce((sum, row) => sum + money(row.total_over), 0), type: "money" },
      { label: "Net Over / Short", value: rows.reduce((sum, row) => sum + money(row.net_variance), 0), type: "money" },
    ],
    tables: [{
      title: "Over / Short by Cashier",
      columns: [
        { key: "cashier", label: "Cashier" },
        { key: "sessions", label: "Sessions", type: "number" },
        { key: "short_sessions", label: "Short", type: "number" },
        { key: "over_sessions", label: "Over", type: "number" },
        { key: "total_short", label: "Total Short", type: "money" },
        { key: "total_over", label: "Total Over", type: "money" },
        { key: "net_variance", label: "Net", type: "money" },
        { key: "largest_short", label: "Largest Short", type: "money" },
        { key: "manager_approvals", label: "Manager Approvals", type: "number" },
      ],
      rows,
    }, {
      title: "Daily Trend",
      columns: [
        { key: "date", label: "Date", type: "date" },
        { key: "sessions", label: "Sessions", type: "number" },
        { key: "net_variance", label: "Net Over / Short", type: "money" },
      ],
      rows: trend,
    }],
  });
};

const getCashierExceptionsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const voidFilter = getFilterCondition("voided_at", type, from, to);
  const createdFilter = getFilterCondition("created_at", type, from, to);
  const cancelFilter = getFilterCondition("o.date", type, from, to);

  const [voids, refunds, discounts, movements, cancels] = await Promise.all([
    query(conn, `
      SELECT voided_by AS username, COUNT(*) AS count, COALESCE(SUM(total), 0) AS amount
      FROM invoices WHERE tenant_id IN (?) AND status = 'VOID' AND ${voidFilter.filter}
      GROUP BY voided_by
    `, [tenantIds, ...voidFilter.params]),
    query(conn, `
      SELECT created_by AS username, COUNT(*) AS count, COALESCE(SUM(amount), 0) AS amount
      FROM invoice_refunds WHERE tenant_id IN (?) AND ${createdFilter.filter}
      GROUP BY created_by
    `, [tenantIds, ...createdFilter.params]),
    query(conn, `
      SELECT created_by AS username, COUNT(*) AS count, COALESCE(SUM(discount_total), 0) AS amount
      FROM invoices WHERE tenant_id IN (?) AND discount_total > 0 AND ${nonVoidInvoiceFilter("")} AND ${createdFilter.filter}
      GROUP BY created_by
    `, [tenantIds, ...createdFilter.params]),
    query(conn, `
      SELECT created_by AS username,
             SUM(CASE WHEN type = 'NO_SALE' THEN 1 ELSE 0 END) AS no_sales,
             SUM(CASE WHEN type = 'PAY_OUT' THEN 1 ELSE 0 END) AS pay_outs
      FROM register_cash_movements WHERE tenant_id IN (?) AND ${createdFilter.filter}
      GROUP BY created_by
    `, [tenantIds, ...createdFilter.params]),
    query(conn, `
      SELECT o.created_by AS username, COUNT(*) AS count
      FROM orders o WHERE o.tenant_id IN (?) AND o.status = 'cancelled' AND ${cancelFilter.filter}
      GROUP BY o.created_by
    `, [tenantIds, ...cancelFilter.params]),
  ]);

  const byUser = new Map();
  const entryFor = (username) => {
    const key = username || "unknown";
    if (!byUser.has(key)) {
      byUser.set(key, { username: key, voids: 0, void_amount: 0, refunds: 0, refund_amount: 0, discounts: 0, discount_amount: 0, no_sales: 0, pay_outs: 0, cancelled_orders: 0 });
    }
    return byUser.get(key);
  };
  voids.forEach((r) => Object.assign(entryFor(r.username), { voids: Number(r.count), void_amount: money(r.amount) }));
  refunds.forEach((r) => Object.assign(entryFor(r.username), { refunds: Number(r.count), refund_amount: money(r.amount) }));
  discounts.forEach((r) => Object.assign(entryFor(r.username), { discounts: Number(r.count), discount_amount: money(r.amount) }));
  movements.forEach((r) => Object.assign(entryFor(r.username), { no_sales: Number(r.no_sales || 0), pay_outs: Number(r.pay_outs || 0) }));
  cancels.forEach((r) => Object.assign(entryFor(r.username), { cancelled_orders: Number(r.count) }));

  const rows = [...byUser.values()].sort((a, b) => (b.void_amount + b.refund_amount + b.discount_amount) - (a.void_amount + a.refund_amount + a.discount_amount));
  const total = (key) => rows.reduce((sum, r) => sum + Number(r[key] || 0), 0);

  return makeReport({
    reportId: "cashier-exceptions",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Voids", value: total("void_amount"), type: "money" },
      { label: "Refunds", value: total("refund_amount"), type: "money" },
      { label: "Discounts", value: total("discount_amount"), type: "money" },
      { label: "No Sales", value: total("no_sales"), type: "number" },
    ],
    tables: [{
      title: "Exceptions by Staff",
      columns: [
        { key: "username", label: "Staff" },
        { key: "voids", label: "Voids", type: "number" },
        { key: "void_amount", label: "Void Amount", type: "money" },
        { key: "refunds", label: "Refunds", type: "number" },
        { key: "refund_amount", label: "Refund Amount", type: "money" },
        { key: "discounts", label: "Discounted Bills", type: "number" },
        { key: "discount_amount", label: "Discount Amount", type: "money" },
        { key: "no_sales", label: "No Sales", type: "number" },
        { key: "pay_outs", label: "Pay Outs", type: "number" },
        { key: "cancelled_orders", label: "Cancelled Orders", type: "number" },
      ],
      rows,
    }],
  });
};

/**
 * Per-staff sales and everything taken off them in a period: voided bills,
 * refunds, bill discounts, item comps / discounts / voids, and no-sale drawer
 * opens. Rows feed utils/staffActivityRules.
 */
const collectStaffActivity = async (conn, type, from, to, tenantIds) => {
  const created = getFilterCondition("created_at", type, from, to);
  const voided = getFilterCondition("voided_at", type, from, to);
  const [sales, voids, refunds, discounts, lines, movements, reprints, reprintVoids] = await Promise.all([
    query(conn, `
      SELECT created_by AS username, COUNT(*) AS bills, COALESCE(SUM(total), 0) AS amount
      FROM invoices WHERE tenant_id IN (?) AND ${nonVoidInvoiceFilter("")} AND ${created.filter}
      GROUP BY created_by
    `, [tenantIds, ...created.params]),
    query(conn, `
      SELECT voided_by AS username, COUNT(*) AS count, COALESCE(SUM(total), 0) AS amount
      FROM invoices WHERE tenant_id IN (?) AND status = 'VOID' AND ${voided.filter}
      GROUP BY voided_by
    `, [tenantIds, ...voided.params]),
    query(conn, `
      SELECT created_by AS username, COUNT(*) AS count, COALESCE(SUM(amount), 0) AS amount
      FROM invoice_refunds WHERE tenant_id IN (?) AND ${created.filter}
      GROUP BY created_by
    `, [tenantIds, ...created.params]),
    query(conn, `
      SELECT created_by AS username, COUNT(*) AS count, COALESCE(SUM(discount_total), 0) AS amount
      FROM invoices WHERE tenant_id IN (?) AND discount_total > 0 AND ${nonVoidInvoiceFilter("")} AND ${created.filter}
      GROUP BY created_by
    `, [tenantIds, ...created.params]),
    query(conn, `
      SELECT performed_by AS username, action, COUNT(*) AS count, COALESCE(SUM(amount), 0) AS amount
      FROM pos_line_adjustments WHERE tenant_id IN (?) AND action IN ('comp', 'discount', 'void') AND ${created.filter}
      GROUP BY performed_by, action
    `, [tenantIds, ...created.params]),
    query(conn, `
      SELECT created_by AS username, SUM(CASE WHEN type = 'NO_SALE' THEN 1 ELSE 0 END) AS no_sales
      FROM register_cash_movements WHERE tenant_id IN (?) AND ${created.filter}
      GROUP BY created_by
    `, [tenantIds, ...created.params]),
    query(conn, `
      SELECT performed_by AS username, COUNT(*) AS count
      FROM invoice_audit_log WHERE tenant_id IN (?) AND action = 'REPRINT' AND ${created.filter}
      GROUP BY performed_by
    `, [tenantIds, ...created.params]),
    query(conn, `
      SELECT i.voided_by AS username, COUNT(*) AS count
      FROM invoices i
      WHERE i.tenant_id IN (?) AND i.status = 'VOID' AND ${voided.filter}
        AND EXISTS (
          SELECT 1 FROM invoice_audit_log al
          WHERE al.tenant_id = i.tenant_id AND al.invoice_id = i.id
            AND al.action = 'REPRINT' AND al.created_at <= i.voided_at
        )
      GROUP BY i.voided_by
    `, [tenantIds, ...voided.params]),
  ]);

  const byUser = new Map();
  const entry = (username) => {
    const key = username || "unknown";
    if (!byUser.has(key)) {
      byUser.set(key, {
        username: key, bills: 0, sales: 0,
        voids: 0, void_amount: 0, refunds: 0, refund_amount: 0, discounts: 0, discount_amount: 0,
        comps: 0, comp_amount: 0, item_discounts: 0, item_discount_amount: 0, item_voids: 0, item_void_amount: 0,
        no_sales: 0, reprints: 0, reprint_then_void: 0,
      });
    }
    return byUser.get(key);
  };
  sales.forEach((r) => Object.assign(entry(r.username), { bills: Number(r.bills), sales: money(r.amount) }));
  voids.forEach((r) => Object.assign(entry(r.username), { voids: Number(r.count), void_amount: money(r.amount) }));
  refunds.forEach((r) => Object.assign(entry(r.username), { refunds: Number(r.count), refund_amount: money(r.amount) }));
  discounts.forEach((r) => Object.assign(entry(r.username), { discounts: Number(r.count), discount_amount: money(r.amount) }));
  lines.forEach((r) => {
    const e = entry(r.username);
    if (r.action === "comp") Object.assign(e, { comps: Number(r.count), comp_amount: money(r.amount) });
    if (r.action === "discount") Object.assign(e, { item_discounts: Number(r.count), item_discount_amount: money(r.amount) });
    if (r.action === "void") Object.assign(e, { item_voids: Number(r.count), item_void_amount: money(r.amount) });
  });
  movements.forEach((r) => Object.assign(entry(r.username), { no_sales: Number(r.no_sales || 0) }));
  reprints.forEach((r) => Object.assign(entry(r.username), { reprints: Number(r.count) }));
  reprintVoids.forEach((r) => Object.assign(entry(r.username), { reprint_then_void: Number(r.count) }));
  return [...byUser.values()];
};

const loadStaffAlertSettings = async (conn, tenantId) => {
  const rows = await query(conn, `SELECT * FROM staff_alert_settings WHERE tenant_id = ? LIMIT 1`, [tenantId]);
  const r = rows[0];
  if (!r) return { ...DEFAULT_STAFF_ALERT_SETTINGS };
  return {
    isEnabled: Boolean(r.is_enabled),
    maxRatePercent: Number(r.max_rate_percent),
    minAmount: Number(r.min_amount),
    peerMultiple: Number(r.peer_multiple),
    maxNoSales: Number(r.max_no_sales),
    maxReprints: r.max_reprints == null ? DEFAULT_STAFF_ALERT_SETTINGS.maxReprints : Number(r.max_reprints),
  };
};

const getUnusualStaffActivityReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const settings = await loadStaffAlertSettings(conn, tenantIds[0]);
  const raw = await collectStaffActivity(conn, type, from, to, tenantIds);
  const { rows, teamRate, flaggedCount } = flagStaffActivity(raw, settings, (n) => `${currency ? `${currency} ` : ""}${Number(n).toFixed(2)}`);
  const total = (key) => rows.reduce((sum, r) => sum + Number(r[key] || 0), 0);

  return makeReport({
    reportId: "unusual-staff-activity",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Staff Flagged", value: flaggedCount, type: "number" },
      { label: "Taken Off Sales", value: total("exception_amount"), type: "money" },
      { label: "Team Rate %", value: teamRate, type: "number" },
      { label: "No-Sale Drawer Opens", value: total("no_sales"), type: "number" },
      { label: "Receipt Reprints", value: total("reprints"), type: "number" },
      { label: "Voided After Reprint", value: total("reprint_then_void"), type: "number" },
    ],
    tables: [{
      title: "Staff Activity",
      columns: [
        { key: "username", label: "Staff" },
        { key: "flag_text", label: "Why Flagged" },
        { key: "sales", label: "Sales", type: "money" },
        { key: "exception_amount", label: "Taken Off", type: "money" },
        { key: "exception_rate", label: "Rate %", type: "number" },
        { key: "void_amount", label: "Voided Bills", type: "money" },
        { key: "refund_amount", label: "Refunds", type: "money" },
        { key: "discount_amount", label: "Bill Discounts", type: "money" },
        { key: "comp_amount", label: "Item Comps", type: "money" },
        { key: "item_discount_amount", label: "Item Discounts", type: "money" },
        { key: "item_void_amount", label: "Item Voids", type: "money" },
        { key: "no_sales", label: "No Sales", type: "number" },
        { key: "reprints", label: "Reprints", type: "number" },
        { key: "reprint_then_void", label: "Voided After Reprint", type: "number" },
      ],
      rows: rows.map(({ flags, ...r }) => r),
    }],
  });
};

/** One business, one day: flagged staff for the Telegram alert and the "check now" preview. */
exports.getStaffActivityForDateDB = async (tenantId, date, currency = "") => {
  const conn = await getMySqlPromiseConnection();
  try {
    const settings = await loadStaffAlertSettings(conn, tenantId);
    const raw = await collectStaffActivity(conn, "custom", date, date, [tenantId]);
    return { settings, ...flagStaffActivity(raw, settings, (n) => `${currency ? `${currency} ` : ""}${Number(n).toFixed(2)}`) };
  } finally {
    conn.release();
  }
};

/**
 * Profit & Loss for a period.
 *
 *   Sales (excl. tax) - refunds - delivery app commission
 *   - food cost (ingredients used by orders x latest purchase-order unit cost)
 *   - wastage (same costing)                              = gross profit
 *   - till pay-outs (register PAY_OUT) - recorded expenses = net profit
 *
 * Ingredients never bought through a completed purchase order have no cost;
 * they are listed so the owner knows the food cost is incomplete.
 */
const LATEST_INGREDIENT_COST_SQL = `
  SELECT tenant_id, inventory_item_id, unit_cost FROM (
    SELECT poi.tenant_id, poi.inventory_item_id, poi.unit_cost,
           ROW_NUMBER() OVER (
             PARTITION BY poi.tenant_id, poi.inventory_item_id
             ORDER BY COALESCE(po.fullfilled_at, po.created_at) DESC, poi.id DESC
           ) AS rn
    FROM inventory_purchase_order_items poi
    JOIN inventory_purchase_orders po ON po.id = poi.purchase_order_id AND po.tenant_id = poi.tenant_id
    WHERE poi.tenant_id IN (?) AND po.status = 'completed' AND poi.unit_cost > 0
  ) ranked WHERE rn = 1`;

const STOCK_USED_SQL = `((il.type = 'OUT' AND il.order_id IS NOT NULL) OR il.type = 'WASTAGE')`;

const getProfitAndLossReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const inv = getFilterCondition("i.created_at", type, from, to);
  const ref = getFilterCondition("f.created_at", type, from, to);
  const stock = getFilterCondition("il.created_at", type, from, to);
  const pay = getFilterCondition("m.created_at", type, from, to);
  const exp = getFilterCondition("e.expense_date", type, from, to);
  const ord = getFilterCondition("o.date", type, from, to);

  const [sales, refunds, commission, stockCost, costCoverage, payouts, expenses] = await Promise.all([
    query(conn, `
      SELECT DATE_FORMAT(i.created_at, '%Y-%m-%d') AS day, COUNT(*) AS bills,
             COALESCE(SUM(i.total - COALESCE(i.tax_total, 0)), 0) AS amount
      FROM invoices i
      WHERE i.tenant_id IN (?) AND ${nonVoidInvoiceFilter()} AND ${inv.filter}
      GROUP BY day
    `, [tenantIds, ...inv.params]),
    query(conn, `
      SELECT DATE_FORMAT(f.created_at, '%Y-%m-%d') AS day, COALESCE(SUM(f.amount), 0) AS amount
      FROM invoice_refunds f
      WHERE f.tenant_id IN (?) AND ${ref.filter}
      GROUP BY day
    `, [tenantIds, ...ref.params]),
    query(conn, `
      SELECT DATE_FORMAT(i.created_at, '%Y-%m-%d') AS day,
             COALESCE(SUM((i.total - COALESCE(i.refunded_total, 0)) * dp.commission_percent / 100), 0) AS amount
      FROM (SELECT DISTINCT o.tenant_id, o.delivery_platform_id, o.invoice_id
            FROM orders o
            WHERE o.tenant_id IN (?) AND o.delivery_platform_id IS NOT NULL AND o.invoice_id IS NOT NULL
              AND o.status <> 'cancelled' AND ${ord.filter}) d
      JOIN invoices i ON i.id = d.invoice_id AND i.tenant_id = d.tenant_id AND ${nonVoidInvoiceFilter()}
      JOIN delivery_platforms dp ON dp.id = d.delivery_platform_id AND dp.tenant_id = d.tenant_id
      GROUP BY day
    `, [tenantIds, ...ord.params]),
    query(conn, `
      SELECT DATE_FORMAT(il.created_at, '%Y-%m-%d') AS day, il.type,
             COALESCE(SUM(il.quantity_change * lc.unit_cost), 0) AS amount
      FROM inventory_logs il
      LEFT JOIN (${LATEST_INGREDIENT_COST_SQL}) lc
        ON lc.inventory_item_id = il.inventory_item_id AND lc.tenant_id = il.tenant_id
      WHERE il.tenant_id IN (?) AND ${STOCK_USED_SQL} AND ${stock.filter}
      GROUP BY day, il.type
    `, [tenantIds, tenantIds, ...stock.params]),
    query(conn, `
      SELECT ii.title, (lc.unit_cost IS NULL) AS missing
      FROM (SELECT DISTINCT il.tenant_id, il.inventory_item_id
            FROM inventory_logs il
            WHERE il.tenant_id IN (?) AND ${STOCK_USED_SQL} AND ${stock.filter}) used
      JOIN inventory_items ii ON ii.id = used.inventory_item_id AND ii.tenant_id = used.tenant_id
      LEFT JOIN (${LATEST_INGREDIENT_COST_SQL}) lc
        ON lc.inventory_item_id = used.inventory_item_id AND lc.tenant_id = used.tenant_id
      ORDER BY ii.title
    `, [tenantIds, ...stock.params, tenantIds]),
    query(conn, `
      SELECT DATE_FORMAT(m.created_at, '%Y-%m-%d') AS day, COALESCE(SUM(m.amount_primary), 0) AS amount
      FROM register_cash_movements m
      WHERE m.tenant_id IN (?) AND m.type = 'PAY_OUT' AND ${pay.filter}
      GROUP BY day
    `, [tenantIds, ...pay.params]),
    query(conn, `
      SELECT DATE_FORMAT(e.expense_date, '%Y-%m-%d') AS day, e.category, COALESCE(SUM(e.amount), 0) AS amount
      FROM expenses e
      WHERE e.tenant_id IN (?) AND ${exp.filter}
      GROUP BY day, e.category
    `, [tenantIds, ...exp.params]),
  ]);

  const r2 = (n) => Math.round(Number(n || 0) * 100) / 100;
  const days = new Map();
  const day = (d) => {
    if (!days.has(d)) days.set(d, { date: d, sales: 0, refunds: 0, commission: 0, food_cost: 0, wastage: 0, payouts: 0, expenses: 0 });
    return days.get(d);
  };
  sales.forEach((r) => { day(r.day).sales += money(r.amount); });
  refunds.forEach((r) => { day(r.day).refunds += money(r.amount); });
  commission.forEach((r) => { day(r.day).commission += money(r.amount); });
  stockCost.forEach((r) => {
    if (r.type === "OUT") day(r.day).food_cost += money(r.amount);
    else day(r.day).wastage += money(r.amount);
  });
  payouts.forEach((r) => { day(r.day).payouts += money(r.amount); });
  const byCategory = {};
  expenses.forEach((r) => {
    day(r.day).expenses += money(r.amount);
    byCategory[r.category] = (byCategory[r.category] || 0) + money(r.amount);
  });

  const daily = [...days.values()]
    .map((d) => {
      const gross = d.sales - d.refunds - d.commission - d.food_cost - d.wastage;
      const net = gross - d.payouts - d.expenses;
      const out = { date: d.date };
      Object.entries({ ...d, gross_profit: gross, net_profit: net }).forEach(([k, v]) => {
        if (k !== "date") out[k] = r2(v);
      });
      return out;
    })
    .sort((a, b) => (a.date < b.date ? -1 : 1));

  const sum = (key) => r2(daily.reduce((s, d) => s + Number(d[key] || 0), 0));
  const totalSales = sum("sales");
  const pct = (n) => (totalSales > 0 ? r2((n / totalSales) * 100) : 0);
  const lines = [
    { line: "Sales (excl. tax)", amount: totalSales },
    { line: "Refunds", amount: -sum("refunds") },
    { line: "Delivery app commission (est.)", amount: -sum("commission") },
    { line: "Food cost (ingredients used)", amount: -sum("food_cost") },
    { line: "Wastage", amount: -sum("wastage") },
    { line: "Gross profit", amount: sum("gross_profit") },
    { line: "Till pay-outs", amount: -sum("payouts") },
    ...Object.entries(byCategory)
      .sort((a, b) => b[1] - a[1])
      .map(([cat, amt]) => ({ line: `Expense: ${cat.replace(/_/g, " ")}`, amount: -r2(amt) })),
    { line: "Net profit", amount: sum("net_profit") },
  ].map((l) => ({ ...l, percent_of_sales: pct(l.amount) }));

  const missing = costCoverage.filter((u) => Number(u.missing) === 1).map((u) => u.title);
  const used = costCoverage.length;

  return makeReport({
    reportId: "profit-and-loss",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Sales (excl. tax)", value: totalSales, type: "money" },
      { label: "Gross Profit", value: sum("gross_profit"), type: "money" },
      { label: "Net Profit", value: sum("net_profit"), type: "money" },
      { label: "Net Margin %", value: pct(sum("net_profit")), type: "number" },
      { label: "Ingredients With a Cost", value: used ? `${used - missing.length} of ${used}` : "No stock used", type: "text" },
    ],
    tables: [
      {
        title: "Profit & Loss",
        columns: [
          { key: "line", label: "Line" },
          { key: "amount", label: "Amount", type: "money" },
          { key: "percent_of_sales", label: "% of Sales", type: "number" },
        ],
        rows: lines,
      },
      {
        title: "By Day",
        columns: [
          { key: "date", label: "Date", type: "date" },
          { key: "sales", label: "Sales", type: "money" },
          { key: "food_cost", label: "Food Cost", type: "money" },
          { key: "commission", label: "App Commission", type: "money" },
          { key: "expenses", label: "Expenses", type: "money" },
          { key: "payouts", label: "Till Pay-outs", type: "money" },
          { key: "gross_profit", label: "Gross Profit", type: "money" },
          { key: "net_profit", label: "Net Profit", type: "money" },
        ],
        rows: daily,
      },
      ...(missing.length
        ? [{
            title: "Ingredients Without a Purchase Price",
            columns: [{ key: "ingredient", label: "Ingredient (add a purchase order with a unit cost to include it in food cost)" }],
            rows: missing.map((m) => ({ ingredient: m })),
          }]
        : []),
    ],
  });
};

const getMenuEngineeringReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const data = await loadMenuEngineeringData(conn, {
    tenantIds,
    dateFilter: getFilterCondition("oi.date", type, from, to),
    nonVoidFilter: nonVoidInvoiceFilter(),
    latestCostSql: LATEST_INGREDIENT_COST_SQL,
  });
  const result = computeMenuEngineering(data);
  const t = result.totals;

  return makeReport({
    reportId: "menu-engineering",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Profit After Food Cost", value: t.profit, type: "money" },
      { label: "Food Cost %", value: t.food_cost_percent ?? 0, type: "number" },
      { label: "Stars", value: t.counts.Star, type: "number" },
      { label: "Plowhorses", value: t.counts.Plowhorse, type: "number" },
      { label: "Puzzles", value: t.counts.Puzzle, type: "number" },
      { label: "Dogs", value: t.counts.Dog, type: "number" },
      { label: "Dishes With a Cost", value: `${t.costed_count} of ${t.dish_count}`, type: "text" },
    ],
    tables: [
      {
        title: "Dishes",
        columns: [
          { key: "dish", label: "Dish" },
          { key: "category", label: "Category" },
          { key: "class", label: "Group" },
          { key: "class_in_category", label: "Group in Category" },
          { key: "quantity_sold", label: "Sold", type: "quantity" },
          { key: "average_price", label: "Avg Price (excl. tax)", type: "money" },
          { key: "cost_per_plate", label: "Cost per Plate", type: "money" },
          { key: "profit_per_plate", label: "Profit per Plate", type: "money" },
          { key: "food_cost_percent", label: "Food Cost %", type: "number" },
          { key: "total_profit", label: "Total Profit", type: "money" },
          { key: "advice", label: "Suggestion" },
        ],
        rows: result.dishes,
      },
      {
        title: "By Category",
        columns: [
          { key: "category", label: "Category" },
          { key: "dishes", label: "Dishes", type: "number" },
          { key: "quantity_sold", label: "Sold", type: "quantity" },
          { key: "sales", label: "Sales (excl. tax)", type: "money" },
          { key: "food_cost", label: "Food Cost", type: "money" },
          { key: "food_cost_percent", label: "Food Cost %", type: "number" },
          { key: "total_profit", label: "Profit", type: "money" },
          { key: "stars", label: "Stars", type: "number" },
          { key: "plowhorses", label: "Plowhorses", type: "number" },
          { key: "puzzles", label: "Puzzles", type: "number" },
          { key: "dogs", label: "Dogs", type: "number" },
        ],
        rows: result.categories,
      },
      {
        title: "By Channel",
        columns: [
          { key: "channel", label: "Channel" },
          { key: "quantity_sold", label: "Sold", type: "quantity" },
          { key: "sales", label: "Sales (excl. tax)", type: "money" },
          { key: "food_cost", label: "Food Cost", type: "money" },
          { key: "commission", label: "App Commission", type: "money" },
          { key: "food_cost_percent", label: "Food Cost %", type: "number" },
          { key: "total_profit", label: "Profit", type: "money" },
        ],
        rows: result.channels,
      },
      ...(result.missing.length
        ? [{
            title: "Dishes Without a Full Cost",
            columns: [
              { key: "dish", label: "Dish (not grouped until costed)" },
              { key: "reason", label: "Reason" },
            ],
            rows: result.missing,
          }]
        : []),
      ...(result.ingredientsWithoutCost.length
        ? [{
            title: "Ingredients Without a Purchase Price",
            columns: [{ key: "ingredient", label: "Ingredient (add a purchase order with a unit cost)" }],
            rows: result.ingredientsWithoutCost.map((ingredient) => ({ ingredient })),
          }]
        : []),
    ],
    charts: [{
      type: "menu-matrix",
      popularity_threshold: t.popularity_threshold,
      average_profit_per_plate: t.average_profit_per_plate,
    }],
  });
};

const getRefundsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("f.created_at", type, from, to);
  const rows = await query(conn, `
    SELECT f.refund_no, f.invoice_id, f.created_at, f.refund_type, f.amount, f.reason_code, f.reason,
           COALESCE(f.payment_type_title, 'Original tender') AS refunded_to, f.created_by, f.approved_by,
           r.name AS register_name
    FROM invoice_refunds f
    LEFT JOIN register_sessions s ON s.id = f.session_id AND s.tenant_id = f.tenant_id
    LEFT JOIN registers r ON r.id = s.register_id AND r.tenant_id = s.tenant_id
    WHERE f.tenant_id IN (?) AND ${filter}
    ORDER BY f.created_at DESC
  `, [tenantIds, ...params]);

  const byReason = new Map();
  rows.forEach((row) => {
    const entry = byReason.get(row.reason_code) || { reason_code: row.reason_code, count: 0, amount: 0 };
    entry.count += 1;
    entry.amount += money(row.amount);
    byReason.set(row.reason_code, entry);
  });

  return makeReport({
    reportId: "refunds-report",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Refunds", value: rows.length, type: "number" },
      { label: "Refunded Amount", value: rows.reduce((sum, row) => sum + money(row.amount), 0), type: "money" },
      { label: "Manager Approved", value: rows.filter((row) => row.approved_by && row.approved_by !== row.created_by).length, type: "number" },
    ],
    tables: [{
      title: "Refunds",
      columns: [
        { key: "refund_no", label: "Refund #" },
        { key: "invoice_id", label: "Invoice" },
        { key: "created_at", label: "Date", type: "datetime" },
        { key: "refund_type", label: "Type" },
        { key: "amount", label: "Amount", type: "money" },
        { key: "reason_code", label: "Reason" },
        { key: "reason", label: "Notes" },
        { key: "refunded_to", label: "Refunded To" },
        { key: "register_name", label: "Register" },
        { key: "created_by", label: "By" },
        { key: "approved_by", label: "Approved By" },
      ],
      rows,
    }, {
      title: "By Reason",
      columns: [
        { key: "reason_code", label: "Reason" },
        { key: "count", label: "Refunds", type: "number" },
        { key: "amount", label: "Amount", type: "money" },
      ],
      rows: [...byReason.values()].sort((a, b) => b.amount - a.amount),
    }],
  });
};

const getCashMovementsReport = async (conn, type, from, to, tenantIds, currency, store) => {
  const { filter, params } = getFilterCondition("m.created_at", type, from, to);
  const rows = await query(conn, `
    SELECT m.created_at, r.name AS register_name, s.z_number, m.type, m.amount_primary, m.amount_secondary,
           m.reason, m.staff_username, m.created_by, m.approved_by
    FROM register_cash_movements m
    JOIN register_sessions s ON s.id = m.session_id AND s.tenant_id = m.tenant_id
    JOIN registers r ON r.id = s.register_id AND r.tenant_id = s.tenant_id
    WHERE m.tenant_id IN (?) AND ${filter}
    ORDER BY m.created_at DESC
  `, [tenantIds, ...params]);

  const totalOf = (movementType) => rows.filter((row) => row.type === movementType).reduce((sum, row) => sum + money(row.amount_primary), 0);
  return makeReport({
    reportId: "cash-movements",
    currency,
    store,
    type,
    from,
    to,
    summary: [
      { label: "Paid In", value: totalOf("PAY_IN"), type: "money" },
      { label: "Paid Out", value: totalOf("PAY_OUT"), type: "money" },
      { label: "Safe Drops", value: totalOf("DROP"), type: "money" },
      { label: "Tip Payouts", value: totalOf("TIP_PAYOUT"), type: "money" },
      { label: "No Sales", value: rows.filter((row) => row.type === "NO_SALE").length, type: "number" },
    ],
    tables: [{
      title: "Movements",
      columns: [
        { key: "created_at", label: "Date", type: "datetime" },
        { key: "register_name", label: "Register" },
        { key: "z_number", label: "Z #" },
        { key: "type", label: "Type" },
        { key: "amount_primary", label: "Amount", type: "money" },
        { key: "amount_secondary", label: "Second Currency", type: "number" },
        { key: "reason", label: "Reason" },
        { key: "staff_username", label: "Paid To" },
        { key: "created_by", label: "By" },
        { key: "approved_by", label: "Approved By" },
      ],
      rows,
    }],
  });
};

const REPORT_BUILDERS = {
  "register-sessions": getRegisterSessionsReport,
  "cash-variance": getCashVarianceReport,
  "cashier-exceptions": getCashierExceptionsReport,
  "refunds-report": getRefundsReport,
  "cash-movements": getCashMovementsReport,
  "sales-summary": getSalesSummaryReport,
  "gross-sales": getGrossSalesReport,
  "net-sales": getNetSalesReport,
  "sales-by-hour": (conn, type, from, to, tenantIds, currency, store) => getGroupedInvoiceReport({
    conn,
    reportId: "sales-by-hour",
    type,
    from,
    to,
    tenantIds,
    currency,
    store,
    groupSelect: "LPAD(HOUR(i.created_at), 2, '0') AS hour",
    groupBy: "LPAD(HOUR(i.created_at), 2, '0')",
    orderBy: "hour ASC",
    tableTitle: "Sales by Hour",
    summaryLabel: "Revenue",
    columns: [
      { key: "hour", label: "Hour" },
      { key: "invoices", label: "Invoices", type: "number" },
      { key: "net_sales", label: "Net Sales", type: "money" },
      { key: "revenue", label: "Revenue", type: "money" },
      { key: "average_order_value", label: "AOV", type: "money" },
    ],
  }),
  "sales-by-day": (conn, type, from, to, tenantIds, currency, store) => getGroupedInvoiceReport({
    conn,
    reportId: "sales-by-day",
    type,
    from,
    to,
    tenantIds,
    currency,
    store,
    groupSelect: "DATE(i.created_at) AS date",
    groupBy: "DATE(i.created_at)",
    orderBy: "date DESC",
    tableTitle: "Sales by Day",
    summaryLabel: "Revenue",
    columns: [
      { key: "date", label: "Date", type: "date" },
      { key: "invoices", label: "Invoices", type: "number" },
      { key: "net_sales", label: "Net Sales", type: "money" },
      { key: "revenue", label: "Revenue", type: "money" },
      { key: "average_order_value", label: "AOV", type: "money" },
    ],
  }),
  "sales-by-month": (conn, type, from, to, tenantIds, currency, store) => getGroupedInvoiceReport({
    conn,
    reportId: "sales-by-month",
    type,
    from,
    to,
    tenantIds,
    currency,
    store,
    groupSelect: "DATE_FORMAT(i.created_at, '%Y-%m') AS month",
    groupBy: "DATE_FORMAT(i.created_at, '%Y-%m')",
    orderBy: "month DESC",
    tableTitle: "Sales by Month",
    summaryLabel: "Revenue",
    columns: [
      { key: "month", label: "Month" },
      { key: "invoices", label: "Invoices", type: "number" },
      { key: "net_sales", label: "Net Sales", type: "money" },
      { key: "revenue", label: "Revenue", type: "money" },
      { key: "average_order_value", label: "AOV", type: "money" },
    ],
  }),
  "sales-by-order-type": getSalesByOrderTypeReport,
  "sales-by-delivery-app": getSalesByDeliveryAppReport,
  "unusual-staff-activity": getUnusualStaffActivityReport,
  "profit-and-loss": getProfitAndLossReport,
  "menu-engineering": getMenuEngineeringReport,
  "sales-by-table": getSalesByTableReport,
  "invoice-detail": getInvoiceDetailReport,
  "voids-cancellations": getVoidsCancellationsReport,
  "average-order-value": getAverageOrderValueReport,
  "payment-summary": getPaymentSummaryReport,
  "cash-report": (conn, type, from, to, tenantIds, currency, store) => getPaymentKeywordReport(conn, type, from, to, tenantIds, currency, store, "cash-report", "Cash Report", ["cash"]),
  "card-report": (conn, type, from, to, tenantIds, currency, store) => getPaymentKeywordReport(conn, type, from, to, tenantIds, currency, store, "card-report", "Card Report", ["card", "credit", "debit"]),
  "unpaid-orders": getUnpaidOrdersReport,
  "payment-type-mix": getPaymentTypeMixReport,
  "top-selling-items": getTopSellingItemsReport,
  "low-selling-items": getLowSellingItemsReport,
  "item-sales": getItemSalesReport,
  "category-sales": getCategorySalesReport,
  "variant-sales": getVariantSalesReport,
  "addon-sales": getAddonSalesReport,
  "menu-price-audit": getMenuPriceAuditReport,
  "customer-summary": getCustomerSummaryReport,
  "new-customers": getNewCustomersReport,
  "returning-customers": getReturningCustomersReport,
  "top-customers": getTopCustomersReport,
  "customer-birthdays": getCustomerBirthdaysReport,
  "member-customers": getMemberCustomersReport,
  "order-status": getOrderStatusReport,
  "kitchen-performance": getKitchenPerformanceReport,
  "token-report": getTokenReport,
  "qr-order-report": getQrOrderReport,
  "table-turnover": getTableTurnoverReport,
  "staff-created-orders": getStaffCreatedOrdersReport,
  "inventory-summary": getInventorySummaryReport,
  "low-stock": getLowStockReport,
  "stock-movements": getStockMovementsReport,
  "wastage": getWastageReport,
  "recipe-usage": getRecipeUsageReport,
  "stock-reorder": getStockReorderReport,
  "tax-summary": getTaxSummaryReport,
  "tax-by-item": getTaxByItemReport,
  "service-charge": getServiceChargeReport,
  "discount-summary": getDiscountSummaryReport,
  "daily-close": getDailyCloseReport,
  "invoice-register": getInvoiceRegisterReport,
  "reservation-summary": getReservationSummaryReport,
  "upcoming-reservations": getUpcomingReservationsReport,
  "reservation-no-show": getReservationNoShowReport,
  "feedback-summary": getFeedbackSummaryReport,
  "negative-feedback": getNegativeFeedbackReport,
  "recommendation-score": getRecommendationScoreReport,
};

/**
 * Remove the internal `business_tenant_id` marker from every table row.
 *
 * Keeps single-business report payloads byte-identical to what they were before
 * Enterprise mode, even though the underlying SELECTs now always fetch it.
 * Returns the report untouched when no row carries the field, so reports built
 * purely from aggregates allocate nothing.
 */
const stripBusinessColumn = (report) => {
  const tables = (report.tables || []).map((table) => {
    if (!(table.rows || []).some((row) => "business_tenant_id" in row)) return table;
    return {
      ...table,
      rows: table.rows.map(({ business_tenant_id, ...rest }) => rest),
    };
  });
  return { ...report, tables };
};

/**
 * Turn a single-business report into a consolidated one.
 *
 * Two additions, and nothing else — the builder's own summary, tables and
 * charts are already correct because its queries ran with `tenant_id IN (?)`
 * across the whole group.
 *
 * 1. A "By Business" table, so a consolidated total can always be broken down
 *    and reconciled. ONE query grouped by tenant_id — never a loop, so a group
 *    with 40 branches costs the same as one with 2.
 * 2. A `business` column on any table whose rows carry `business_tenant_id`
 *    (the detail-level reports select it). Injected as the SECOND column, right
 *    after the row's own identifier, matching the requested layout
 *    (Invoice | Business | Customer | …).
 *
 * Names come from the scope the middleware already resolved, so no join against
 * `tenants` is needed.
 */
const decorateWithBusinesses = async (conn, report, tenantIds, scope, type, from, to) => {
  const nameOf = (tenantId) =>
    scope?.businessNames?.[tenantId] || `#${tenantId}`;

  // --- 1. per-business breakdown -------------------------------------------
  const { filter, params } = getFilterCondition("created_at", type, from, to);
  const perBusiness = await query(conn, `
    SELECT
      tenant_id,
      COUNT(*) AS invoice_count,
      COALESCE(SUM(sub_total), 0) AS net_sales,
      COALESCE(SUM(tax_total), 0) AS tax_total,
      COALESCE(SUM(total), 0) AS total
    FROM invoices
    WHERE tenant_id IN (?) AND ${filter}
    GROUP BY tenant_id
  `, [tenantIds, ...params]);

  const byTenant = new Map(perBusiness.map((r) => [Number(r.tenant_id), r]));

  // Every business in the group is listed, including ones with no activity in
  // the period — a business missing from a comparison reads as a data error.
  const businessRows = tenantIds
    .map((tenantId) => {
      const row = byTenant.get(Number(tenantId));
      return {
        business: nameOf(tenantId),
        invoice_count: Number(row?.invoice_count || 0),
        net_sales: money(row?.net_sales),
        tax_total: money(row?.tax_total),
        total: money(row?.total),
      };
    })
    .sort((a, b) => b.total - a.total);

  // --- 2. Business column on detail rows ------------------------------------
  const tables = (report.tables || []).map((table) => {
    const carriesBusiness = (table.rows || []).some(
      (row) => row.business_tenant_id !== undefined && row.business_tenant_id !== null
    );
    if (!carriesBusiness) return table;

    const rows = table.rows.map(({ business_tenant_id, ...rest }) => ({
      ...rest,
      business: nameOf(business_tenant_id),
    }));

    const columns = [...table.columns];
    columns.splice(1, 0, { key: "business", label: "Business" });

    return { ...table, columns, rows };
  });

  return {
    ...report,
    scope: "all",
    businessCount: tenantIds.length,
    tables: [
      ...tables,
      {
        title: "By Business",
        columns: [
          { key: "business", label: "Business" },
          { key: "invoice_count", label: "Invoices", type: "number" },
          { key: "net_sales", label: "Net Sales", type: "money" },
          { key: "tax_total", label: "Tax", type: "money" },
          { key: "total", label: "Total", type: "money" },
        ],
        rows: businessRows,
      },
    ],
  };
};

/**
 * Reports that must NOT be consolidated across a business group.
 *
 * These describe the physical, operational running of ONE restaurant: its
 * tables and floor, its kitchen queue, its recipes and stock movements, its
 * staff shifts. Their rows are keyed by things that only exist per business —
 * "Table 1" and a token number exist independently in every branch — so a
 * combined view would silently merge unrelated things rather than sum them.
 *
 * Anything not listed here aggregates: sales, revenue, financial, payment, tax,
 * customer, reservation, feedback and inventory-summary reports.
 */
const SINGLE_BUSINESS_ONLY_REPORTS = new Set([
  "sales-by-table",      // "Table 1" exists in every branch
  "table-turnover",      // same
  "kitchen-performance", // per-kitchen queue timings
  "token-report",        // token sequences restart per business
  "order-status",        // live operational queue
  "qr-order-report",     // per-venue QR terminals
  "staff-created-orders",// staff belong to one business
  "recipe-usage",        // recipes are defined per business
  "stock-movements",     // physical stock ledger of one store
  "wastage",             // same
  "stock-reorder",       // reorder is actioned per store
  "menu-price-audit",    // menus are per business
  "daily-close",         // a cash-drawer/close-out of one till
  "register-sessions",   // tills and Z numbers are per business
  "cash-variance",       // cashiers belong to one business
  "cashier-exceptions",  // same
  "unusual-staff-activity", // same; thresholds are per business
  "refunds-report",      // refund numbers restart per business
  "cash-movements",      // drawer ledger of one store
  "menu-engineering",    // menus, recipes and averages are per business
]);
exports.SINGLE_BUSINESS_ONLY_REPORTS = SINGLE_BUSINESS_ONLY_REPORTS;

/** True when `reportId` can be shown in Enterprise "All Businesses" mode. */
exports.isReportConsolidatable = (reportId) =>
  Boolean(REPORT_BUILDERS[reportId]) && !SINGLE_BUSINESS_ONLY_REPORTS.has(reportId);

/**
 * Build one report.
 *
 * `scope` is the resolved data scope (Phase 1, middlewares/data_scope). Builders
 * receive the tenant id ARRAY it resolves to, which is why every query in this
 * file filters with `tenant_id IN (?)` — one id in single-business mode, the
 * whole business group when consolidating. No builder has scope logic of its
 * own, and there is no second set of SQL.
 *
 * `currencyTenantId` is a genuine single tenant, because currency and store
 * letterhead come from one business's `store_details`. The caller passes the
 * owner's currently selected business.
 */
exports.getReportByIdDB = async (reportId, type, from, to, scope, currencyTenantId = null) => {
  const builder = REPORT_BUILDERS[reportId];
  if (!builder) {
    const error = new Error("Unknown report");
    error.statusCode = 404;
    throw error;
  }

  // Reuses the Phase 1 helper, so an empty scope throws here rather than
  // producing an unscoped query.
  const { params: [tenantIds] } = tenantFilter(scope);
  const isConsolidated = tenantIds.length > 1;

  if (isConsolidated && SINGLE_BUSINESS_ONLY_REPORTS.has(reportId)) {
    const error = new Error("Report requires a single business");
    error.statusCode = 409;
    error.requiresSingleBusiness = true;
    throw error;
  }

  const storeTenantId = currencyTenantId || tenantIds[0];

  const conn = await getMySqlPromiseConnection();
  try {
    const currency = await getCurrencyDB(storeTenantId);
    const storeSettings = await getStoreSettingDB(storeTenantId);
    const store = {
      name: storeSettings?.store_name || "POS AllKh",
      address: storeSettings?.address || "",
      phone: storeSettings?.phone || "",
      email: storeSettings?.email || "",
      image: storeSettings?.store_image || null,
    };

    const report = await builder(conn, type, from, to, tenantIds, currency, store);

    // Detail queries always SELECT `business_tenant_id` so the consolidated view
    // can label each row. It is an internal field: strip it when there is only
    // one business, so those responses stay exactly what they were before
    // Enterprise mode and no consumer sees a new key.
    if (!isConsolidated) return stripBusinessColumn(report);

    return await decorateWithBusinesses(conn, report, tenantIds, scope, type, from, to);
  } finally {
    conn.release();
  }
};

exports.getOrdersCountDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const { filter, params } = getFilterCondition("date", type, from, to);
    const rows = await query(conn, `SELECT COUNT(*) AS todays_orders FROM orders WHERE tenant_id IN (?) AND ${filter}`, [tenantIds, ...params]);
    return rows[0].todays_orders;
  } finally {
    conn.release();
  }
};

exports.getNewCustomerCountDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const { filter, params } = getFilterCondition("created_at", type, from, to);
    const rows = await query(conn, `SELECT COUNT(*) AS new_customers_count FROM customers WHERE tenant_id IN (?) AND ${filter}`, [tenantIds, ...params]);
    return rows[0].new_customers_count;
  } finally {
    conn.release();
  }
};

exports.getRepeatCustomerCountDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const { filter, params } = getFilterCondition("date", type, from, to);
    const rows = await query(conn, `SELECT COUNT(DISTINCT customer_id) AS todays_repeat_customers FROM orders WHERE tenant_id IN (?) AND ${filter} AND customer_type = 'CUSTOMER'`, [tenantIds, ...params]);
    return rows[0].todays_repeat_customers;
  } finally {
    conn.release();
  }
};

exports.getAverageOrderValueDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const totals = await getInvoiceTotals(conn, type, from, to, tenantIds);
    return totals.average_order_value;
  } finally {
    conn.release();
  }
};

exports.getTotalPaymentsByPaymentTypesDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const rows = await getPaymentRows(conn, type, from, to, tenantIds);
    return rows.map((row) => ({ title: row.payment_type, total: row.total, invoice_count: row.invoice_count }));
  } finally {
    conn.release();
  }
};

exports.getTotalCustomersDB = async (scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const rows = await query(conn, "SELECT COUNT(*) AS total_customer FROM customers WHERE tenant_id IN (?)", [tenantIds]);
    return rows[0].total_customer;
  } finally {
    conn.release();
  }
};

exports.getRevenueDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const totals = await getInvoiceTotals(conn, type, from, to, tenantIds);
    return totals.total_sales;
  } finally {
    conn.release();
  }
};

exports.getTotalTaxDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const totals = await getInvoiceTotals(conn, type, from, to, tenantIds);
    return totals.tax_total;
  } finally {
    conn.release();
  }
};

exports.getTotalServiceChargeDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const totals = await getInvoiceTotals(conn, type, from, to, tenantIds);
    return totals.service_charge_total;
  } finally {
    conn.release();
  }
};

exports.getTotalNetRevenueDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const totals = await getInvoiceTotals(conn, type, from, to, tenantIds);
    return totals.net_sales;
  } finally {
    conn.release();
  }
};

exports.getTopSellingItemsDB = async (type, from, to, scope) => {
  // Accepts a resolved data scope, an id array, or a bare tenant id.
  const { params: [tenantIds] } = tenantFilter(scope);
  const conn = await getMySqlPromiseConnection();
  try {
    const rows = await getTopSellingItems(conn, type, from, to, tenantIds);
    return rows.map((row) => ({ ...row, orders_count: row.quantity_sold }));
  } finally {
    conn.release();
  }
};
