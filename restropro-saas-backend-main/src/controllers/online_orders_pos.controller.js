/**
 * Staff / POS Controller for Online Ordering Settings & Incoming Pickup/Delivery Queue
 * Mounted at `/api/v1/online-orders`
 */
const { resolveSessionForRequestDB } = require("../services/register.service");
const {
  getOnlineOrderingSettingsDB,
  upsertOnlineOrderingSettingsDB,
  setOnlineOrderingPauseDB,
  getPosOnlineOrdersDB,
  approveOnlineOrderDB,
  rejectOnlineOrderDB,
  updateOnlineOrderStatusDB,
} = require("../services/online_ordering.service");
const { uploadBannerImage } = require("../services/mobile_banners.service");
const { getStoreSettingDB } = require("../services/settings.service");

exports.getSettings = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const [settings, store] = await Promise.all([
      getOnlineOrderingSettingsDB(tenantId),
      getStoreSettingDB(tenantId),
    ]);
    return res.status(200).json({
      success: true,
      settings,
      storeCode: store?.unique_qr_code || String(tenantId),
      storeName: store?.store_name || "",
    });
  } catch (error) {
    console.error("[online_orders_pos] getSettings error:", error);
    return res.status(500).json({ success: false, message: "Could not load online ordering settings." });
  }
};

exports.updateSettings = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const settings = await upsertOnlineOrderingSettingsDB(tenantId, req.body || {});
    const io = req.app.get("io");
    if (io) {
      io.to(String(tenantId)).emit("online_ordering_settings_updated", {
        is_enabled: settings.is_enabled,
        is_paused: settings.is_paused,
        pause_reason: settings.pause_reason,
      });
    }
    return res.status(200).json({ success: true, settings });
  } catch (error) {
    console.error("[online_orders_pos] updateSettings error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not save online ordering settings.",
    });
  }
};

exports.uploadBanner = async (req, res) => {
  try {
    const image = await uploadBannerImage(req.user.tenant_id, req.files?.image);
    return res.status(200).json({ success: true, image });
  } catch (error) {
    if (!error.statusCode) console.error("[online_orders_pos] uploadBanner error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not upload the picture.",
    });
  }
};

exports.togglePause = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const { is_paused, pause_reason } = req.body || {};
    const settings = await setOnlineOrderingPauseDB(tenantId, Boolean(is_paused), pause_reason);
    const io = req.app.get("io");
    if (io) {
      io.to(String(tenantId)).emit("online_ordering_settings_updated", {
        is_enabled: settings.is_enabled,
        is_paused: settings.is_paused,
        pause_reason: settings.pause_reason,
      });
    }
    return res.status(200).json({ success: true, settings });
  } catch (error) {
    console.error("[online_orders_pos] togglePause error:", error);
    return res.status(500).json({ success: false, message: "Could not update pause state." });
  }
};

exports.listPosOnlineOrders = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const { status = "active", limit = 60 } = req.query || {};
    const [orders, settings] = await Promise.all([
      getPosOnlineOrdersDB(tenantId, { status, limit }),
      getOnlineOrderingSettingsDB(tenantId),
    ]);
    return res.status(200).json({
      success: true,
      orders,
      is_enabled: settings.is_enabled,
      is_paused: settings.is_paused,
      pause_reason: settings.pause_reason,
    });
  } catch (error) {
    console.error("[online_orders_pos] listPosOnlineOrders error:", error);
    return res.status(500).json({ success: false, message: "Could not load online orders." });
  }
};

exports.approveOrder = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const io = req.app.get("io");
    const { eta_minutes } = req.body || {};
    const result = await approveOnlineOrderDB(io, tenantId, req.params.id, {
      username: req.user.username || req.user.name || "Cashier",
      etaMinutes: eta_minutes,
    });
    return res.status(200).json({ success: true, ...result });
  } catch (error) {
    console.error("[online_orders_pos] approveOrder error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not approve online order.",
    });
  }
};

exports.rejectOrder = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const io = req.app.get("io");
    const { reason } = req.body || {};
    const order = await rejectOnlineOrderDB(io, tenantId, req.params.id, { reason });
    return res.status(200).json({ success: true, order });
  } catch (error) {
    console.error("[online_orders_pos] rejectOrder error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not reject online order.",
    });
  }
};

exports.updateStatus = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const io = req.app.get("io");
    const { status, eta_minutes, driver_name, driver_phone, payment_status } = req.body || {};
    const order = await updateOnlineOrderStatusDB(io, tenantId, req.params.id, {
      status,
      etaMinutes: eta_minutes,
      driverName: driver_name,
      driverPhone: driver_phone,
      paymentStatus: payment_status,
      session: await resolveSessionForRequestDB(
        tenantId,
        parseInt(req.headers["x-register-id"], 10) || null,
        req.user.username
      ),
      username: req.user.username,
    });
    return res.status(200).json({ success: true, order });
  } catch (error) {
    console.error("[online_orders_pos] updateStatus error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not update order status.",
    });
  }
};
