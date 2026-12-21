require("dotenv").config({});

const express = require("express");
const i18n = require('i18n');
const morgan = require("morgan");
const {rateLimit} = require("express-rate-limit");
const cors = require("cors");
// const path = require("path")
// const rfs = require("rotating-file-stream");
const cookieParser = require("cookie-parser");
const userAgent = require('express-useragent');
const { CONFIG, LANGUAGES } = require("./config");
const fileUpload = require("express-fileupload")
const path = require("path")

// routes import
const authRoutes = require("./routes/auth.routes");
const settingsRoutes = require("./routes/settings.routes");
const customerRoutes = require("./routes/customer.routes");
const loyaltyRoutes = require("./routes/loyalty.routes");
const reservationRoutes = require("./routes/reservation.routes");
const userRoutes = require("./routes/user.routes");
const menuItemRoutes = require("./routes/menu_item.routes");
const addonLibraryRoutes = require("./routes/addon_library.routes");
const posRoutes = require("./routes/pos.routes");
const kitchenRoutes = require("./routes/kitchen.routes")
const waiterRoutes = require("./routes/waiter.routes")
const ordersRoutes = require("./routes/orders.routes")
const invoiceRoutes = require("./routes/invoice.routes")
const invoiceAuditLogRoutes = require("./routes/invoice_audit_log.routes")
const dashboardRoutes = require("./routes/dashboard.routes")
const reportsRoutes = require("./routes/reports.routes")
const qrMenuRoutes = require("./routes/qrmenu.routes")
const feedbackRoutes = require("./routes/feedback.routes")
const superAdminRoutes = require("./routes/superadmin.routes")
const inventoryRoutes = require("./routes/inventory.routes");
const planRoutes = require("./routes/plans.routes");
const orderStatusDisplayRoutes = require("./routes/order_status_display.routes");
const deviceRoutes = require("./routes/device.routes");
const businessGroupRoutes = require("./routes/business_group.routes");
const shiftRosterRoutes = require("./routes/shift_roster.routes");
const kitchenStationRoutes = require("./routes/kitchen_stations.routes");
const telegramRoutes = require("./routes/telegram.routes");
const vendorRoutes = require("./routes/vendor.routes");
const purchaseOrderRoutes = require("./routes/purchase_order.routes");
const promotionsRoutes = require("./routes/promotions.routes");
const customerGroupsRoutes = require("./routes/customer_groups.routes");
const profileRoutes = require("./routes/profile.routes");
const registerRoutes = require("./routes/register.routes");
const pmsRoutes = require("./routes/pms.routes");
const waitlistRoutes = require("./routes/waitlist.routes");
const deliveryPlatformRoutes = require("./routes/delivery_platform.routes");
const staffAlertsRoutes = require("./routes/staff_alerts.routes");
const expensesRoutes = require("./routes/expenses.routes");
const networkRoutes = require("./routes/network.routes");
const publicReceiptRoutes = require("./routes/public_receipt.routes");
const mobileOrderingRoutes = require("./routes/mobile_ordering.routes");
const onlineOrdersPosRoutes = require("./routes/online_orders_pos.routes");
// routes import


const app = express();

/**
 * Middlewares
 * */
// create write stream for logs
// const accessLogStream = rfs.createStream("access.log", {
//   interval: '1d',
//   path: path.join(__dirname, '../log')
// })

// const limiter = rateLimit({
//   max: 1000,
//   windowMs: 60000,
//   legacyHeaders: false,
//   standardHeaders: true,
//   message: "You exceeded limits! hold on",
// });


var corsWhitelist = (CONFIG.FRONTEND_DOMAIN || "")
  .split(",")
  .map((domain) => domain.trim())
  .filter(Boolean);

var corsOptions = {
  credentials: true,
  origin: function (origin, callback) {
    if (!origin) {
      return callback(null, true);
    }

    if (corsWhitelist.indexOf(origin) !== -1) {
      return callback(null, true);
    }

    try {
      const parsed = new URL(origin);
      const hostname = parsed.hostname.toLowerCase();

      // Permit production domain and subdomains (allkh.app, pos.allkh.app)
      if (
        hostname === "allkh.app" ||
        hostname.endsWith(".allkh.app") ||
        hostname === "10.36.200.125" ||
        hostname === "localhost" ||
        hostname === "127.0.0.1"
      ) {
        return callback(null, true);
      }

      // Check without protocol/port against any whitelist entry
      const matchesWhitelist = corsWhitelist.some((item) => {
        try {
          const itemUrl = new URL(item.startsWith("http") ? item : `http://${item}`);
          return itemUrl.hostname.toLowerCase() === hostname;
        } catch {
          return false;
        }
      });

      if (matchesWhitelist) {
        return callback(null, true);
      }
    } catch (e) {}

    console.warn(`[CORS] Blocked origin: ${origin}`);
    callback(new Error("Not allowed by CORS"));
  },
};

i18n.configure({
  locales: LANGUAGES,
  directory: path.join(__dirname, '../translations' , 'locales'),
  defaultLocale: 'en',
  cookie: 'lang',
  queryParameter: 'lang',
});

app.use(cors(corsOptions));
app.use(cookieParser());
app.use(i18n.init);
app.use(userAgent.express());
app.use('/api/v1/auth/stripe-webhook', express.raw({ type: 'application/json' }));
// Raster receipt / KOT images are sent as base64 and exceed the 100kb default.
app.use("/api/v1/pos/printers", express.json({ limit: "6mb" }));
app.use(express.json());
// app.use(morgan("combined", {stream: accessLogStream}));
app.use(fileUpload({
  preserveExtension: true,
  safeFileNames: true,
  useTempFiles: true,
  tempFileDir: path.join(__dirname, "../tmp")
}))
app.use("/public", express.static(path.join(__dirname, "../public")))
app.use(morgan("tiny"));
// app.use(limiter);
/**
 * Middlewares
 * */


// routes
app.use("/api/v1/auth", authRoutes);
app.use("/api/v1/settings", settingsRoutes);
app.use("/api/v1/customers", customerRoutes);
app.use("/api/v1/loyalty", loyaltyRoutes);
app.use("/api/v1/reservations", reservationRoutes);
app.use("/api/v1/waitlist", waitlistRoutes);
app.use("/api/v1/delivery-platforms", deliveryPlatformRoutes);
app.use("/api/v1/staff-alerts", staffAlertsRoutes);
app.use("/api/v1/expenses", expensesRoutes);
app.use("/api/v1/network", networkRoutes);
app.use("/api/v1/users", userRoutes);
app.use("/api/v1/menu-items", menuItemRoutes);
app.use("/api/v1/addon-library", addonLibraryRoutes);
app.use("/api/v1/pos", posRoutes);
app.use("/api/v1/kitchen", kitchenRoutes);
app.use("/api/v1/waiter", waiterRoutes);
app.use("/api/v1/orders", ordersRoutes);
app.use("/api/v1/invoices", invoiceRoutes);
app.use("/api/v1/invoice-audit-logs", invoiceAuditLogRoutes);
app.use("/api/v1/dashboard", dashboardRoutes);
app.use("/api/v1/reports", reportsRoutes);
app.use("/api/v1/qrmenu", qrMenuRoutes);
app.use("/api/v1/feedback", feedbackRoutes);
// Mounted before the broader "/api/v1/superadmin" prefix so business-group
// requests are matched here directly instead of falling through superAdminRoutes.
app.use("/api/v1/superadmin/business-groups", businessGroupRoutes);
app.use("/api/v1/superadmin", superAdminRoutes);
app.use("/api/v1/inventory", inventoryRoutes);
app.use("/api/v1/plans", planRoutes);
app.use("/api/v1/order-status-display", orderStatusDisplayRoutes);
app.use("/api/v1/devices", deviceRoutes);
app.use("/api/v1/kitchen-stations", kitchenStationRoutes);
app.use("/api/v1/shift-roster", shiftRosterRoutes);
app.use("/api/v1/telegram", telegramRoutes);
app.use("/api/v1/vendors", vendorRoutes);
app.use("/api/v1/suppliers", vendorRoutes);
app.use("/api/v1/purchase-orders", purchaseOrderRoutes);
app.use("/api/v1/promotions", promotionsRoutes);
app.use("/api/v1/customer-groups", customerGroupsRoutes);
app.use("/api/v1/profile", profileRoutes);
app.use("/api/v1/register", registerRoutes);
app.use("/api/v1/pms", pmsRoutes);
app.use("/api/v1/mobile", mobileOrderingRoutes);
app.use("/api/v1/online-orders", onlineOrdersPosRoutes);
app.use("/api/v1/public", publicReceiptRoutes);
// routes

app.get("/", (req, res)=>{
  res.send("⚡️");
});

app.get("/health", (req, res) => {
  res.json({ status: "ok" });
});

app.get("/api/v1/health", (req, res) => {
  res.json({ status: "ok" });
});


module.exports = app;
