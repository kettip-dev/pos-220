const { Router } = require("express");
const { rateLimit } = require("express-rate-limit");
const { createRateLimitStore } = require("../utils/rate_limit.util");
const { resolveMobileTenant, requireCustomerAuth } = require("../middlewares/mobile_auth.middleware");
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
} = require("../controllers/mobile_ordering.controller");

const router = Router();

const otpRequestLimiter = rateLimit({
  max: 6,
  windowMs: 5 * 60 * 1000,
  legacyHeaders: false,
  standardHeaders: true,
  store: createRateLimitStore("mobile_otp_request"),
  message: { success: false, code: "RATE_LIMITED", message: "Too many OTP requests. Please wait a few minutes." },
});

const otpVerifyLimiter = rateLimit({
  max: 15,
  windowMs: 5 * 60 * 1000,
  legacyHeaders: false,
  standardHeaders: true,
  store: createRateLimitStore("mobile_otp_verify"),
  message: { success: false, code: "RATE_LIMITED", message: "Too many verification attempts. Please try again later." },
});

const orderCreateLimiter = rateLimit({
  max: 15,
  windowMs: 5 * 60 * 1000,
  legacyHeaders: false,
  standardHeaders: true,
  store: createRateLimitStore("mobile_create_order"),
  message: { success: false, code: "RATE_LIMITED", message: "Too many orders placed in a short time." },
});

// Provider webhooks (no storeCode in URL because gateway posts by tran_id)
router.post("/webhooks/:provider", paymentGatewayWebhook);

// Public store catalog + quote (guest browsing supported)
router.get("/:storeCode/init", resolveMobileTenant, getMobileStoreInit);
router.post("/:storeCode/quote", resolveMobileTenant, getOrderQuote);

// Customer Phone + OTP Auth
router.post("/:storeCode/auth/request-otp", resolveMobileTenant, otpRequestLimiter, requestOtp);
router.post("/:storeCode/auth/verify-otp", resolveMobileTenant, otpVerifyLimiter, verifyOtp);

// Authenticated customer endpoints
router.patch("/:storeCode/profile", resolveMobileTenant, requireCustomerAuth, updateProfile);
router.post("/:storeCode/auth/fcm-token", resolveMobileTenant, requireCustomerAuth, registerFcmToken);

router.get("/:storeCode/loyalty", resolveMobileTenant, requireCustomerAuth, getCustomerLoyalty);

router.get("/:storeCode/addresses", resolveMobileTenant, requireCustomerAuth, listAddresses);
router.post("/:storeCode/addresses", resolveMobileTenant, requireCustomerAuth, createAddress);
router.delete("/:storeCode/addresses/:addressId", resolveMobileTenant, requireCustomerAuth, deleteAddress);

router.post("/:storeCode/orders", resolveMobileTenant, requireCustomerAuth, orderCreateLimiter, createOrder);
router.get("/:storeCode/orders", resolveMobileTenant, requireCustomerAuth, listCustomerOrders);
router.get("/:storeCode/orders/:orderId", resolveMobileTenant, requireCustomerAuth, getCustomerOrderDetail);
router.post(
  "/:storeCode/orders/:orderId/simulate-payment",
  resolveMobileTenant,
  requireCustomerAuth,
  simulateSandboxPaymentConfirm
);

module.exports = router;
