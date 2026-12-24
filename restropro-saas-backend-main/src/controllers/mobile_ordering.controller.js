/**
 * Public / Customer-Authenticated Mobile App Ordering Controller
 * Mounted at `/api/v1/mobile`
 */
const { getAllMenuItemsDB, getAllAddonsDB, getAllVariantsDB } = require("../services/menu_item.service");
const { getCategoriesDB, getStoreSettingDB } = require("../services/settings.service");
const { getSuperAdminImageStorageConfigDB } = require("../services/image_storage.service");
const { signCustomerToken, verifyCustomerToken } = require("../middlewares/mobile_auth.middleware");
const { getTenantLoyaltySettingsDB, getCustomerLoyaltySummaryDB, getCustomerLoyaltyHistoryDB } = require("../services/loyalty.service");
const {
  getOnlineOrderingSettingsDB,
  evaluateStoreAvailability,
  requestCustomerOtpDB,
  verifyCustomerOtpDB,
  updateCustomerProfileDB,
  registerCustomerFcmTokenDB,
  getCustomerAddressesDB,
  createCustomerAddressDB,
  deleteCustomerAddressDB,
  calculateOnlineOrderQuoteDB,
  createOnlineOrderDB,
  getCustomerOnlineOrdersDB,
  getCustomerOrdersAcrossBranchesDB,
  getOnlineOrderByIdDB,
  handlePaymentWebhookDB,
  linkVerifiedCustomerDB,
  cancelOnlineOrderByCustomerDB,
  deleteCustomerAppDataDB,
  getPopularItemIdsDB,
} = require("../services/online_ordering.service");
const { getComboGroupsDB } = require("../services/combo.service");
const { bannersForApp } = require("../services/mobile_banners.service");
const { cambodiaClock, getMobileOffersDB, rateOnlineOrderDB, releaseUnpaidHoldsDB } = require("../services/online_order_benefits.service");
const { getMobileBranchesDB, areSiblingBranchesDB } = require("../services/mobile_branches.service");

exports.getMobileStoreInit = async (req, res) => {
  try {
    const tenantId = req.mobileTenantId;
    const [store, onlineSettings, categories, menuItems, addons, variants, storageConfig, popularItemIds, comboGroups, offers] =
      await Promise.all([
        getStoreSettingDB(tenantId),
        getOnlineOrderingSettingsDB(tenantId),
        getCategoriesDB(tenantId),
        getAllMenuItemsDB(tenantId),
        getAllAddonsDB(tenantId),
        getAllVariantsDB(tenantId),
        getSuperAdminImageStorageConfigDB(),
        getPopularItemIdsDB(tenantId),
        getComboGroupsDB(tenantId),
        getMobileOffersDB(tenantId),
      ]);

    const availability = evaluateStoreAvailability(onlineSettings);

    // A combo with nothing to choose from cannot be ordered.
    const formattedItems = (menuItems || [])
      .filter((item) => Number(item.is_enabled) !== 0 && (Number(item.is_combo) !== 1 || comboGroups[item.id]))
      .map((item) => ({
        id: item.id,
        title: item.title,
        description: item.description || "",
        price: Number(item.price || 0),
        category_id: item.category_id,
        category_title: item.category_title,
        image: item.image || null,
        is_sold_out: Boolean(item.is_sold_out),
        stock_limit: item.stock_limit !== null && item.stock_limit !== undefined ? Number(item.stock_limit) : null,
        prep_minutes: item.prep_minutes ? Number(item.prep_minutes) : null,
        tax_rate: Number(item.tax_rate || 0),
        tax_type: item.tax_type || null,
        translations: item.translations || null,
        dietary_tags: item.dietary_tags ? String(item.dietary_tags).split(",") : [],
        combo_groups: (Number(item.is_combo) === 1 ? comboGroups[item.id] : []).map((g) => ({
          id: g.id,
          title: g.title,
          min_select: g.min_select,
          max_select: g.max_select,
          options: g.options
            .filter((o) => Number(o.is_enabled) !== 0)
            .map((o) => ({
              id: o.id,
              title: o.title,
              variant_title: o.variant_title || null,
              translations: o.translations || null,
              extra_price: Number(o.extra_price || 0),
              is_sold_out: Boolean(o.is_sold_out),
            })),
        })),
        variants: (variants || [])
          .filter((v) => Number(v.item_id) === Number(item.id))
          .map((v) => ({ id: v.id, title: v.title, price: Number(v.price || 0) })),
        addons: (addons || [])
          .filter((a) => Number(a.item_id) === Number(item.id) && Number(a.is_enabled) !== 0)
          .map((a) => ({ id: a.id, title: a.title, price: Number(a.price || 0) })),
      }));

    const visibleCategories = (categories || []).filter((c) => Number(c.is_enabled) !== 0);
    const now = cambodiaClock();
    const two = (n) => String(n).padStart(2, "0");
    const banners = bannersForApp(onlineSettings.banners, {
      today: `${now.getFullYear()}-${two(now.getMonth() + 1)}-${two(now.getDate())}`,
      itemIds: new Set(formattedItems.map((i) => Number(i.id))),
      categoryIds: new Set(visibleCategories.map((c) => Number(c.id))),
    });

    let imageStorage = { mode: "local", publicUrl: null };
    if (storageConfig && storageConfig.status === 1 && storageConfig.credentials) {
      imageStorage = {
        mode: "cloud",
        publicUrl: storageConfig.credentials.public_url || null,
      };
    }

    return res.status(200).json({
      success: true,
      store: {
        tenant_id: tenantId,
        store_code: store?.unique_qr_code || req.storeCode,
        name: store?.store_name || "Restaurant",
        address: store?.address || "",
        phone: store?.phone || "",
        logo: store?.store_image || null,
        currency: store?.currency || "USD",
        exchange_rate_usd_to_khr: Number(store?.exchange_rate_usd_to_khr || 4100),
        brand_primary_color: onlineSettings.brand_primary_color,
        brand_banner_url: onlineSettings.brand_banner_url || null,
        store_lat: onlineSettings.store_lat,
        store_lng: onlineSettings.store_lng,
      },
      ordering: {
        ...availability,
        pickup_enabled: onlineSettings.pickup_enabled,
        delivery_enabled: onlineSettings.delivery_enabled,
        prep_time_minutes: onlineSettings.prep_time_minutes,
        max_delivery_radius_km: onlineSettings.max_delivery_radius_km,
        min_order_amount: onlineSettings.min_order_amount,
        delivery_fee_tiers: onlineSettings.delivery_fee_tiers,
        operating_hours: onlineSettings.operating_hours,
        cod_enabled: onlineSettings.cod_enabled,
        online_payment_enabled: onlineSettings.online_payment_enabled,
        payment_provider: onlineSettings.payment_provider,
        payment_sandbox: onlineSettings.payment_sandbox,
      },
      categories: visibleCategories,
      menuItems: formattedItems,
      popularItemIds,
      offers,
      banners,
      imageStorage,
    });
  } catch (error) {
    console.error("[mobile_ordering] getMobileStoreInit error:", error);
    return res.status(500).json({ success: false, message: "Could not load store menu." });
  }
};

exports.requestOtp = async (req, res) => {
  try {
    const { phone } = req.body || {};
    const result = await requestCustomerOtpDB(req.mobileTenantId, phone);
    return res.status(200).json({ success: true, ...result });
  } catch (error) {
    console.error("[mobile_ordering] requestOtp error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not send verification code.",
    });
  }
};

exports.verifyOtp = async (req, res) => {
  try {
    const { phone, code, name, fcm_token, platform } = req.body || {};
    const customer = await verifyCustomerOtpDB(req.mobileTenantId, phone, code, name);
    const token = signCustomerToken({
      tenantId: req.mobileTenantId,
      phone: customer.phone,
      name: customer.name,
    });

    if (fcm_token) {
      await registerCustomerFcmTokenDB(req.mobileTenantId, customer.phone, fcm_token, platform || "android");
    }

    return res.status(200).json({
      success: true,
      token,
      customer,
    });
  } catch (error) {
    console.error("[mobile_ordering] verifyOtp error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not verify code.",
    });
  }
};

/** Branches the customer can order from. */
exports.listBranches = async (req, res) => {
  try {
    const branches = await getMobileBranchesDB(req.mobileTenantId);
    return res.status(200).json({ success: true, branches });
  } catch (error) {
    console.error("[mobile_ordering] listBranches error:", error);
    return res.status(500).json({ success: false, message: "Could not load branches." });
  }
};

/**
 * Swap a token from another branch of the same business for one of this branch,
 * so the customer verifies their phone only once.
 */
exports.exchangeBranchToken = async (req, res) => {
  let session;
  try {
    session = verifyCustomerToken(String(req.headers.authorization || "").replace(/^Bearer\s+/i, ""));
  } catch {
    return res.status(401).json({
      success: false,
      code: "INVALID_CUSTOMER_TOKEN",
      message: "Your session has expired. Please verify your phone number again.",
    });
  }
  try {
    if (!(await areSiblingBranchesDB(session.tenant_id, req.mobileTenantId))) {
      return res.status(403).json({
        success: false,
        code: "TENANT_MISMATCH",
        message: "Session does not belong to this restaurant.",
      });
    }
    const customer = await linkVerifiedCustomerDB(req.mobileTenantId, session.phone, session.name);
    const token = signCustomerToken({ tenantId: req.mobileTenantId, phone: customer.phone, name: customer.name });
    return res.status(200).json({ success: true, token, customer });
  } catch (error) {
    console.error("[mobile_ordering] exchangeBranchToken error:", error);
    return res.status(500).json({ success: false, message: "Could not switch branch." });
  }
};

exports.cancelOrder = async (req, res) => {
  try {
    const order = await cancelOnlineOrderByCustomerDB(
      req.app.get("io"),
      req.mobileTenantId,
      req.params.orderId,
      req.customer.phone
    );
    return res.status(200).json({ success: true, order });
  } catch (error) {
    console.error("[mobile_ordering] cancelOrder error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not cancel order.",
    });
  }
};

exports.deleteAccount = async (req, res) => {
  try {
    await deleteCustomerAppDataDB(req.mobileTenantId, req.customer.phone);
    return res.status(200).json({ success: true });
  } catch (error) {
    console.error("[mobile_ordering] deleteAccount error:", error);
    return res.status(500).json({ success: false, message: "Could not delete account." });
  }
};

exports.updateProfile = async (req, res) => {
  try {
    const { name, email } = req.body || {};
    const customer = await updateCustomerProfileDB(req.mobileTenantId, req.customer.phone, { name, email });
    // Orders take the customer name from the token, so issue one with the new name.
    const token = signCustomerToken({ tenantId: req.mobileTenantId, phone: customer.phone, name: customer.name });
    return res.status(200).json({ success: true, customer, token });
  } catch (error) {
    console.error("[mobile_ordering] updateProfile error:", error);
    return res.status(500).json({ success: false, message: "Could not update profile." });
  }
};

exports.registerFcmToken = async (req, res) => {
  try {
    const { fcm_token, platform } = req.body || {};
    if (!fcm_token) {
      return res.status(400).json({ success: false, message: "fcm_token is required." });
    }
    await registerCustomerFcmTokenDB(req.mobileTenantId, req.customer.phone, fcm_token, platform || "android");
    return res.status(200).json({ success: true });
  } catch (error) {
    console.error("[mobile_ordering] registerFcmToken error:", error);
    return res.status(500).json({ success: false, message: "Could not register push token." });
  }
};

exports.listAddresses = async (req, res) => {
  try {
    const addresses = await getCustomerAddressesDB(req.mobileTenantId, req.customer.phone);
    return res.status(200).json({ success: true, addresses });
  } catch (error) {
    console.error("[mobile_ordering] listAddresses error:", error);
    return res.status(500).json({ success: false, message: "Could not load addresses." });
  }
};

exports.createAddress = async (req, res) => {
  try {
    const address = await createCustomerAddressDB(req.mobileTenantId, req.customer.phone, req.body || {});
    return res.status(201).json({ success: true, address });
  } catch (error) {
    console.error("[mobile_ordering] createAddress error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not save address.",
    });
  }
};

exports.deleteAddress = async (req, res) => {
  try {
    const removed = await deleteCustomerAddressDB(req.mobileTenantId, req.customer.phone, req.params.addressId);
    if (!removed) return res.status(404).json({ success: false, message: "Address not found." });
    return res.status(200).json({ success: true });
  } catch (error) {
    console.error("[mobile_ordering] deleteAddress error:", error);
    return res.status(500).json({ success: false, message: "Could not delete address." });
  }
};

exports.getOrderQuote = async (req, res) => {
  try {
    const { items, fulfillment_type, delivery_address, promo_code, redeem_points } = req.body || {};
    const quote = await calculateOnlineOrderQuoteDB(req.mobileTenantId, {
      items,
      fulfillmentType: fulfillment_type,
      deliveryAddress: delivery_address,
      promoCode: promo_code,
      redeemPoints: Boolean(redeem_points),
      customerPhone: req.customer?.phone || null,
    });
    return res.status(200).json({ success: true, quote });
  } catch (error) {
    console.error("[mobile_ordering] getOrderQuote error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not calculate order quote.",
    });
  }
};

exports.createOrder = async (req, res) => {
  try {
    const io = req.app.get("io");
    const proto = req.headers["x-forwarded-proto"] || req.protocol;
    const host = req.headers["x-forwarded-host"] || req.get("host");
    const callbackBaseUrl = host ? `${proto}://${host}` : null;

    const result = await createOnlineOrderDB(io, req.mobileTenantId, req.customer, {
      ...(req.body || {}),
      callbackBaseUrl,
    });

    return res.status(201).json({
      success: true,
      order: result.order,
      paymentSession: result.paymentSession,
    });
  } catch (error) {
    console.error("[mobile_ordering] createOrder error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not place order.",
    });
  }
};

exports.listCustomerOrders = async (req, res) => {
  try {
    // all_branches=1: every branch of this business, for the app's order history
    const orders =
      req.query.all_branches === "1"
        ? await getCustomerOrdersAcrossBranchesDB(
            await getMobileBranchesDB(req.mobileTenantId),
            req.customer.phone,
            req.query.limit
          )
        : await getCustomerOnlineOrdersDB(req.mobileTenantId, req.customer.phone, req.query.limit);
    return res.status(200).json({ success: true, orders });
  } catch (error) {
    console.error("[mobile_ordering] listCustomerOrders error:", error);
    return res.status(500).json({ success: false, message: "Could not load orders." });
  }
};

exports.getCustomerLoyalty = async (req, res) => {
  try {
    await releaseUnpaidHoldsDB(req.mobileTenantId, req.customer.phone);
    const [settings, summary, history] = await Promise.all([
      getTenantLoyaltySettingsDB(req.mobileTenantId),
      getCustomerLoyaltySummaryDB(req.customer.phone, req.mobileTenantId),
      getCustomerLoyaltyHistoryDB(req.customer.phone, req.mobileTenantId, 1, 50),
    ]);
    return res.status(200).json({
      success: true,
      loyalty: {
        enabled: Boolean(settings?.is_enabled),
        points_balance: summary?.points_balance || 0,
        lifetime_points_earned: summary?.lifetime_points_earned || 0,
        membership_tier: summary?.membership_tier || "Standard",
        points_per_dollar_spent: Number(settings?.points_per_dollar_spent || 0),
        dollar_value_per_point: Number(settings?.dollar_value_per_point || 0),
        min_points_to_redeem: Number(settings?.min_points_to_redeem || 0),
        history: history.transactions.map((t) => ({
          id: t.id,
          type: t.transaction_type,
          points: Number(t.points),
          created_at: t.created_at,
        })),
      },
    });
  } catch (error) {
    console.error("[mobile_ordering] getCustomerLoyalty error:", error);
    return res.status(500).json({ success: false, message: "Could not load loyalty points." });
  }
};

exports.rateOrder = async (req, res) => {
  try {
    await rateOnlineOrderDB(req.mobileTenantId, req.params.orderId, req.customer.phone, req.body || {});
    return res.status(200).json({ success: true });
  } catch (error) {
    console.error("[mobile_ordering] rateOrder error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not save your rating.",
    });
  }
};

exports.getCustomerOrderDetail = async (req, res) => {
  try {
    const order = await getOnlineOrderByIdDB(req.mobileTenantId, req.params.orderId, req.customer.phone);
    if (!order) return res.status(404).json({ success: false, message: "Order not found." });
    return res.status(200).json({ success: true, order });
  } catch (error) {
    console.error("[mobile_ordering] getCustomerOrderDetail error:", error);
    return res.status(500).json({ success: false, message: "Could not load order details." });
  }
};

/** Sandbox-only helper endpoint so mobile QA can simulate a successful ABA PayWay KHQR scan. */
exports.simulateSandboxPaymentConfirm = async (req, res) => {
  try {
    const io = req.app.get("io");
    const order = await getOnlineOrderByIdDB(req.mobileTenantId, req.params.orderId, req.customer.phone);
    if (!order) return res.status(404).json({ success: false, message: "Order not found." });
    if (!order.payment_provider || !order.payment_provider_ref) {
      return res.status(400).json({ success: false, message: "Order does not have an active online payment session." });
    }

    const result = await handlePaymentWebhookDB(io, order.payment_provider, {
      body: { tran_id: order.payment_provider_ref, status: "0" },
      headers: req.headers,
      isSandboxSimulation: true,
      tenantIdHint: req.mobileTenantId,
    });

    return res.status(200).json({ success: true, ...result });
  } catch (error) {
    console.error("[mobile_ordering] simulateSandboxPaymentConfirm error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Could not confirm sandbox payment.",
    });
  }
};

/** Provider-agnostic payment gateway webhook (e.g., POST /api/v1/mobile/webhooks/aba_payway). */
exports.paymentGatewayWebhook = async (req, res) => {
  try {
    const io = req.app.get("io");
    const providerId = req.params.provider;
    const result = await handlePaymentWebhookDB(io, providerId, {
      body: req.body || {},
      headers: req.headers,
    });
    return res.status(200).json({ success: true, ...result });
  } catch (error) {
    console.error("[mobile_ordering] paymentGatewayWebhook error:", error);
    return res.status(error.statusCode || 500).json({
      success: false,
      message: error.statusCode ? error.message : "Webhook processing error.",
    });
  }
};
