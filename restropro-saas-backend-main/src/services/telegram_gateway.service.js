/**
 * Verification codes through the Telegram Gateway API
 * (https://core.telegram.org/gateway/api).
 *
 * One platform-wide token (TELEGRAM_GATEWAY_TOKEN) is used for every
 * restaurant. Telegram charges the account for each delivered code and refunds
 * codes that are not delivered within their ttl.
 */
const GATEWAY_URL = (process.env.TELEGRAM_GATEWAY_URL || "https://gatewayapi.telegram.org").replace(/\/+$/, "");
const REQUEST_TIMEOUT_MS = 10000;

const getToken = () => (process.env.TELEGRAM_GATEWAY_TOKEN || "").trim();

exports.isTelegramGatewayConfigured = () => Boolean(getToken());

const callGateway = async (method, params) => {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS);
  try {
    const res = await fetch(`${GATEWAY_URL}/${method}`, {
      method: "POST",
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${getToken()}` },
      body: JSON.stringify(params),
      signal: controller.signal,
    });
    const body = await res.json().catch(() => null);
    if (!body?.ok) throw new Error(body?.error || `HTTP ${res.status}`);
    return body.result;
  } catch (err) {
    if (err.name === "AbortError") throw new Error("TIMEOUT");
    throw err;
  } finally {
    clearTimeout(timer);
  }
};

/**
 * Send `code` to a phone number's Telegram account. Never throws: returns
 * { status: 'sent' | 'failed' | 'skipped', requestId, error }.
 */
exports.sendTelegramCode = async (phone, code, ttlSeconds) => {
  if (!getToken()) return { status: "skipped", requestId: null, error: "Telegram Gateway is not configured" };
  try {
    const result = await callGateway("sendVerificationMessage", {
      phone_number: phone,
      code: String(code),
      ttl: ttlSeconds,
    });
    return { status: "sent", requestId: result?.request_id || null, error: null };
  } catch (err) {
    console.error("[telegram_gateway] send failed:", err.message);
    return { status: "failed", requestId: null, error: err.message };
  }
};

/** Tell Telegram the code was entered, so conversion shows in the Gateway account. Best effort. */
exports.reportTelegramCodeEntered = async (requestId, code) => {
  if (!requestId || !getToken()) return;
  try {
    await callGateway("checkVerificationStatus", { request_id: requestId, code: String(code) });
  } catch (err) {
    console.error("[telegram_gateway] status report failed:", err.message);
  }
};
