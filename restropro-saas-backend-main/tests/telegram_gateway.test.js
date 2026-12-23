const test = require("node:test");
const assert = require("node:assert");
const gateway = require("../src/services/telegram_gateway.service");

const originalFetch = global.fetch;
const reply = (body) => async (url, options) => {
  calls.push({ url, headers: options.headers, body: JSON.parse(options.body) });
  return { status: 200, json: async () => body };
};
let calls = [];

test.beforeEach(() => {
  calls = [];
  process.env.TELEGRAM_GATEWAY_TOKEN = "token";
});
test.after(() => {
  global.fetch = originalFetch;
  delete process.env.TELEGRAM_GATEWAY_TOKEN;
});

test("does not call Telegram without a token", async () => {
  delete process.env.TELEGRAM_GATEWAY_TOKEN;
  global.fetch = reply({ ok: true });
  assert.strictEqual((await gateway.sendTelegramCode("+85512345678", "123456", 300)).status, "skipped");
  assert.strictEqual(calls.length, 0);
});

test("sends our own code to the phone number", async () => {
  global.fetch = reply({ ok: true, result: { request_id: "r1" } });
  const sent = await gateway.sendTelegramCode("+85512345678", "123456", 300);
  assert.deepStrictEqual(sent, { status: "sent", requestId: "r1", error: null });
  assert.match(calls[0].url, /\/sendVerificationMessage$/);
  assert.strictEqual(calls[0].headers.Authorization, "Bearer token");
  assert.deepStrictEqual(calls[0].body, { phone_number: "+85512345678", code: "123456", ttl: 300 });
});

test("reports a number that is not on Telegram instead of throwing", async () => {
  global.fetch = reply({ ok: false, error: "PHONE_NUMBER_NOT_FOUND" });
  const sent = await gateway.sendTelegramCode("+85599999999", "123456", 300);
  assert.strictEqual(sent.status, "failed");
  assert.strictEqual(sent.error, "PHONE_NUMBER_NOT_FOUND");
});

test("a network failure is reported, not thrown", async () => {
  global.fetch = async () => {
    throw new Error("offline");
  };
  assert.strictEqual((await gateway.sendTelegramCode("+85512345678", "123456", 300)).status, "failed");
  await gateway.reportTelegramCodeEntered("r1", "123456");
});
