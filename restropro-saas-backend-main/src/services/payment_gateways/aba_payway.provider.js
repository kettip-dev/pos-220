/**
 * ABA PayWay Payment Gateway Provider (Cambodia KHQR + ABA Mobile + Cards).
 *
 * Implements the standard POS AllKh payment gateway interface so additional
 * regional gateways (Bakong Open API KHQR, Wing, ACLEDA) can be added cleanly
 * without touching order checkout logic.
 */
const crypto = require("crypto");

const DEFAULT_SANDBOX_URL = "https://checkout-sandbox.payway.com.kh";
const DEFAULT_LIVE_URL = "https://checkout.payway.com.kh";

const formatReqTimeUtc = (date = new Date()) => {
  const pad = (n) => String(n).padStart(2, "0");
  return (
    date.getUTCFullYear() +
    pad(date.getUTCMonth() + 1) +
    pad(date.getUTCDate()) +
    pad(date.getUTCHours()) +
    pad(date.getUTCMinutes()) +
    pad(date.getUTCSeconds())
  );
};

const computeHmacSha512Base64 = (payload, apiKey) =>
  crypto.createHmac("sha512", String(apiKey)).update(String(payload)).digest("base64");

const buildTranId = (order) => {
  // ABA PayWay tran_id max length is 20 alphanumeric chars
  const suffix = String(order.id || Date.now()).padStart(6, "0").slice(-6);
  const stamp = String(Date.now()).slice(-8);
  return `BP${stamp}${suffix}`.slice(0, 20);
};

/**
 * Create an ABA PayWay KHQR / ABA Mobile payment session.
 * When `sandbox` is true and live credentials are not configured, returns a
 * deterministic sandbox payload so mobile & POS flows can be tested end-to-end.
 */
exports.createPaymentSession = async ({
  order,
  customer,
  credentials = {},
  sandbox = true,
  callbackUrl = null,
  returnUrl = null,
}) => {
  const tranId = buildTranId(order);
  const amountStr = Number(order.grand_total || 0).toFixed(2);
  const reqTime = formatReqTimeUtc();
  const expiresAt = new Date(Date.now() + 15 * 60 * 1000).toISOString();

  const merchantId = (credentials?.merchant_id || "").trim();
  const apiKey = (credentials?.api_key || "").trim();
  const baseUrl = (
    credentials?.base_url ||
    (sandbox ? DEFAULT_SANDBOX_URL : DEFAULT_LIVE_URL)
  ).replace(/\/+$/, "");

  // Sandbox stub mode when merchant keys have not been provisioned yet
  if (!merchantId || !apiKey) {
    if (!sandbox) {
      const err = new Error("ABA PayWay merchant_id and api_key are required for live payments.");
      err.statusCode = 400;
      throw err;
    }

    const mockQrString = `00020101021229370016abaakhppxxx@abaa010900000000052045812530384054${String(
      amountStr.length
    ).padStart(2, "0")}${amountStr}5802KH5912BONGPOS_TEST6010Phnom Penh62240120${tranId}6304ABCD`;

    return {
      provider: "aba_payway",
      mode: "sandbox_simulated",
      providerRef: tranId,
      amount: Number(amountStr),
      currency: "USD",
      paymentOption: "abapay_khqr",
      qrString: mockQrString,
      qrImage: null,
      abapayDeeplink: `abamobilebank://ababank.com?type=payway&tran_id=${encodeURIComponent(tranId)}&amount=${amountStr}`,
      checkoutUrl: null,
      expiresAt,
      canSimulateConfirm: true,
    };
  }

  // Live or real ABA PayWay Sandbox API call (Generate QR / Purchase API v1)
  const paymentOption = "abapay_khqr";
  const currency = "USD";
  const firstName = (customer?.name || "Customer").split(" ")[0].slice(0, 20);
  const lastName = (customer?.name || "").split(" ").slice(1).join(" ").slice(0, 20);
  const phone = (customer?.phone || "").replace(/\D/g, "").slice(0, 20);
  const email = (customer?.email || "").slice(0, 50);
  const returnUrlB64 = callbackUrl ? Buffer.from(callbackUrl).toString("base64") : "";
  const continueSuccessUrl = returnUrl || "";

  // Standard ABA PayWay Purchase/QR hash concatenation order
  const hashInput =
    reqTime +
    merchantId +
    tranId +
    amountStr +
    "" + // items
    "" + // shipping
    firstName +
    lastName +
    email +
    phone +
    "" + // type
    paymentOption +
    returnUrlB64 +
    "" + // cancel_url
    continueSuccessUrl +
    "" + // return_deeplink
    currency +
    "" + // custom_fields
    ""; // return_params

  const hash = computeHmacSha512Base64(hashInput, apiKey);

  const form = new FormData();
  form.append("req_time", reqTime);
  form.append("merchant_id", merchantId);
  form.append("tran_id", tranId);
  form.append("amount", amountStr);
  form.append("firstname", firstName);
  form.append("lastname", lastName);
  form.append("email", email);
  form.append("phone", phone);
  form.append("payment_option", paymentOption);
  form.append("currency", currency);
  if (returnUrlB64) form.append("return_url", returnUrlB64);
  if (continueSuccessUrl) form.append("continue_success_url", continueSuccessUrl);
  form.append("hash", hash);

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 12000);
  try {
    const res = await fetch(`${baseUrl}/api/payment-gateway/v1/payments/purchase`, {
      method: "POST",
      body: form,
      signal: controller.signal,
    });
    const raw = await res.text();
    let parsed = null;
    try {
      parsed = JSON.parse(raw);
    } catch {
      parsed = null;
    }

    if (!res.ok || (parsed?.status && parsed.status.code && String(parsed.status.code) !== "00")) {
      const reason = parsed?.status?.message || parsed?.description || raw.slice(0, 200) || `HTTP ${res.status}`;
      const err = new Error(`ABA PayWay session creation failed: ${reason}`);
      err.statusCode = 502;
      throw err;
    }

    return {
      provider: "aba_payway",
      mode: sandbox ? "sandbox_live" : "live",
      providerRef: tranId,
      amount: Number(amountStr),
      currency,
      paymentOption,
      qrString: parsed?.qrString || parsed?.qr_string || null,
      qrImage: parsed?.qrImage || parsed?.qr_image || null,
      abapayDeeplink: parsed?.abapay_deeplink || parsed?.abapayDeeplink || null,
      checkoutUrl: parsed?.checkout_qr_url || null,
      expiresAt,
      canSimulateConfirm: Boolean(sandbox),
    };
  } catch (err) {
    if (err.name === "AbortError") {
      const timeoutErr = new Error("ABA PayWay request timed out.");
      timeoutErr.statusCode = 504;
      throw timeoutErr;
    }
    throw err;
  } finally {
    clearTimeout(timeout);
  }
};

/**
 * Verify an ABA PayWay webhook / callback payload.
 * Returns { verified, isPaid, providerRef, rawStatus }.
 */
exports.verifyWebhook = ({ body = {}, headers = {}, credentials = {}, sandbox = true }) => {
  const tranId = String(body.tran_id || body.tranId || "").trim();
  const status = body.status !== undefined ? String(body.status) : "";
  const apv = String(body.apv || "");
  const receivedHash = String(body.hash || headers["x-payway-hash"] || "").trim();

  if (!tranId) {
    return { verified: false, isPaid: false, providerRef: null, reason: "Missing tran_id" };
  }

  const apiKey = (credentials?.api_key || "").trim();
  if (apiKey && receivedHash) {
    const expectedHash = computeHmacSha512Base64(tranId + apv + status, apiKey);
    const validSig =
      expectedHash.length === receivedHash.length &&
      crypto.timingSafeEqual(Buffer.from(expectedHash), Buffer.from(receivedHash));
    if (!validSig && !sandbox) {
      return { verified: false, isPaid: false, providerRef: tranId, reason: "Invalid ABA PayWay signature" };
    }
  } else if (!sandbox && apiKey) {
    return { verified: false, isPaid: false, providerRef: tranId, reason: "Missing ABA PayWay signature" };
  }

  const isPaid = status === "0" || status === "00" || status.toLowerCase() === "approved" || status.toLowerCase() === "paid";
  return {
    verified: true,
    isPaid,
    providerRef: tranId,
    rawStatus: status,
  };
};

exports.metadata = {
  id: "aba_payway",
  name: "ABA PayWay (KHQR & ABA Mobile)",
  description: "Accept KHQR, ABA Mobile deep-link, and cards via ABA PayWay merchant API.",
  credentialFields: [
    { key: "merchant_id", label: "Merchant ID", secret: false },
    { key: "api_key", label: "Public / API Key (HMAC Secret)", secret: true },
    { key: "base_url", label: "Custom Endpoint URL (optional)", secret: false },
  ],
};
