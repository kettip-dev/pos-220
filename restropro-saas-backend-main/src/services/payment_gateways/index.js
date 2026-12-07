/**
 * Pluggable Payment Gateway Registry for Online Ordering.
 * Add new Cambodian or international providers (Bakong KHQR, Wing, ACLEDA, Stripe)
 * here by implementing `{ createPaymentSession, verifyWebhook, metadata }`.
 */
const abaPayWayProvider = require("./aba_payway.provider");

const PROVIDERS = {
  aba_payway: abaPayWayProvider,
};

exports.getPaymentGateway = (providerId = "aba_payway") => {
  const key = String(providerId || "aba_payway").toLowerCase().trim();
  const provider = PROVIDERS[key];
  if (!provider) {
    const err = new Error(`Unsupported payment gateway provider: ${providerId}`);
    err.statusCode = 400;
    throw err;
  }
  return provider;
};

exports.listPaymentGateways = () =>
  Object.values(PROVIDERS).map((p) => p.metadata);
