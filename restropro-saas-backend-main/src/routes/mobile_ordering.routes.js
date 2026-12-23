const { Router } = require("express");
const { rateLimit } = require("express-rate-limit");
const { normalizePhone } = require("../utils/phone");
const { createRateLimitStore } = require("../utils/rate_limit.util");
const { resolveMobileTenant, requireCustomerAuth, optionalCustomerAuth } = require("../middlewares/mobile_auth.middleware");
const {
  getMobileStoreInit,
  requestOtp,
  verifyOtp,
  updateProfile,
  registerFcmToken,
  listAddresses,
  createAddress,
  deleteAddress,
  getOrderQuote,
  createOrder,
  listCustomerOrders,
  getCustomerOrderDetail,
  getCustomerLoyalty,
  simulateSandboxPaymentConfirm,
  paymentGatewayWebhook,
  listBranches,
  exchangeBranchToken,
  cancelOrder,
  rateOrder,
  deleteAccount,
} = require("../controllers/mobile_ordering.controller");

const router = Router();

// The API sits behind a proxy, so every customer shares one IP address here.
// Limit by phone number (or signed-in customer) instead.
const phoneKey = (req) => `${req.mobileTenantId}:${normalizePhone(req.body?.phone)}`;
const customerKey = (req) => `${req.mobileTenantId}:${req.customer.phone}`;

const otpRequestLimiter = rateLimit({
  max: 6,
  windowMs: 5 * 60 * 1000,
  keyGenerator: phoneKey,
  legacyHeaders: false,
  standardHeaders: true,
  store: createRateLimitStore("mobile_otp_request"),
  message: { success: false, code: "RATE_LIMITED", message: "Too many OTP requests. Please wait a few minutes." },
});

// Each code is paid for, so also cap what one store can send if someone cycles through numbers.
const otpStoreLimiter = rateLimit({
  max: 100,
  windowMs: 10 * 60 * 1000,
  keyGenerator: (req) => String(req.mobileTenantId),
  legacyHeaders: false,
  standardHeaders: true,
  store: createRateLimitStore("mobile_otp_store"),
  message: { success: false, code: "RATE_LIMITED", message: "Sign-in is busy right now. Please try again in a few minutes." },
});

const otpVerifyLimiter = rateLimit({
  max: 15,
  windowMs: 5 * 60 * 1000,
  keyGenerator: phoneKey,
  legacyHeaders: false,
  standardHeaders: true,
  store: createRateLimitStore("mobile_otp_verify"),
  message: { success: false, code: "RATE_LIMITED", message: "Too many verification attempts. Please try again later." },
});

const orderCreateLimiter = rateLimit({
  max: 15,
  windowMs: 5 * 60 * 1000,
  keyGenerator: customerKey,
  legacyHeaders: false,
  standardHeaders: true,
  store: createRateLimitStore("mobile_create_order"),
  message: { success: false, code: "RATE_LIMITED", message: "Too many orders placed in a short time." },
});

// Provider webhooks (no storeCode in URL because gateway posts by tran_id)
router.post("/webhooks/:provider", paymentGatewayWebhook);

// Public store catalog + quote (guest browsing supported)
router.get("/:storeCode/init", resolveMobileTenant, getMobileStoreInit);
router.get("/:storeCode/branches", resolveMobileTenant, listBranches);
router.post("/:storeCode/quote", resolveMobileTenant, optionalCustomerAuth, getOrderQuote);

// Customer Phone + OTP Auth
router.post("/:storeCode/auth/request-otp", resolveMobileTenant, otpRequestLimiter, otpStoreLimiter, requestOtp);
router.post("/:storeCode/auth/verify-otp", resolveMobileTenant, otpVerifyLimiter, verifyOtp);
router.post("/:storeCode/auth/branch-token", resolveMobileTenant, exchangeBranchToken);

// Authenticated customer endpoints
router.patch("/:storeCode/profile", resolveMobileTenant, requireCustomerAuth, updateProfile);
router.delete("/:storeCode/account", resolveMobileTenant, requireCustomerAuth, deleteAccount);
router.post("/:storeCode/auth/fcm-token", resolveMobileTenant, requireCustomerAuth, registerFcmToken);

router.get("/:storeCode/loyalty", resolveMobileTenant, requireCustomerAuth, getCustomerLoyalty);

router.get("/:storeCode/addresses", resolveMobileTenant, requireCustomerAuth, listAddresses);
router.post("/:storeCode/addresses", resolveMobileTenant, requireCustomerAuth, createAddress);
router.delete("/:storeCode/addresses/:addressId", resolveMobileTenant, requireCustomerAuth, deleteAddress);

router.post("/:storeCode/orders", resolveMobileTenant, requireCustomerAuth, orderCreateLimiter, createOrder);
router.get("/:storeCode/orders", resolveMobileTenant, requireCustomerAuth, listCustomerOrders);
router.get("/:storeCode/orders/:orderId", resolveMobileTenant, requireCustomerAuth, getCustomerOrderDetail);
router.post("/:storeCode/orders/:orderId/cancel", resolveMobileTenant, requireCustomerAuth, cancelOrder);
router.post("/:storeCode/orders/:orderId/rating", resolveMobileTenant, requireCustomerAuth, rateOrder);
router.post(
  "/:storeCode/orders/:orderId/simulate-payment",
  resolveMobileTenant,
  requireCustomerAuth,
  simulateSandboxPaymentConfirm
);

module.exports = router;
