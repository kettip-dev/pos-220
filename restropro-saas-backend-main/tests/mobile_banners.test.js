// Run: node --test --test-force-exit tests/mobile_banners.test.js
const test = require("node:test");
const assert = require("node:assert");

// These rules need no database, and loading the real one would start migrations.
process.env.CREDENTIAL_ENCRYPTION_KEY = "0".repeat(64);
const dbPath = require.resolve("../src/config/mysql.db");
require.cache[dbPath] = {
  id: dbPath,
  filename: dbPath,
  loaded: true,
  exports: { getMySqlPromiseConnection: async () => assert.fail("no database in this test") },
};
const { normalizeBanners, bannersForApp } = require("../src/services/mobile_banners.service");

const image = "/public/5/banner-abc";

test("a banner keeps its picture, link and dates", () => {
  assert.deepStrictEqual(
    normalizeBanners(5, [
      { image, title: " New drinks ", link_type: "item", link_id: "12", starts_on: "2026-12-01", ends_on: "" },
    ]),
    [{ image, title: "New drinks", link_type: "item", link_id: 12, starts_on: "2026-12-01", ends_on: null }]
  );
});

test("pictures of another store, other files and outside addresses are refused", () => {
  for (const bad of ["/public/6/banner-abc", "/public/5/logo", "/public/5/banner-/../../x", "https://example.com/a.png", ""]) {
    assert.throws(() => normalizeBanners(5, [{ image: bad }]), { statusCode: 400 });
  }
});

test("too many banners and dates in the wrong order are refused", () => {
  assert.throws(() => normalizeBanners(5, Array(9).fill({ image })), { statusCode: 400 });
  assert.throws(() => normalizeBanners(5, [{ image, starts_on: "2026-12-05", ends_on: "2026-12-01" }]), {
    statusCode: 400,
  });
});

test("the app gets only banners of today, and no link to a dish that is gone", () => {
  const banners = normalizeBanners(5, [
    { image, title: "over", ends_on: "2026-12-23" },
    { image, title: "later", starts_on: "2026-12-25" },
    { image, title: "last day", ends_on: "2026-12-24", link_type: "item", link_id: 1 },
    { image, title: "gone", link_type: "item", link_id: 99 },
  ]);
  const shown = bannersForApp(banners, { today: "2026-12-24", itemIds: new Set([1]), categoryIds: new Set() });
  assert.deepStrictEqual(shown, [
    { image, title: "last day", link_type: "item", link_id: 1 },
    { image, title: "gone", link_type: "none", link_id: null },
  ]);
});
