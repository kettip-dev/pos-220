// Run: node --test --test-force-exit tests/app_order_benefits.test.js
const test = require("node:test");
const assert = require("node:assert");

process.env.CREDENTIAL_ENCRYPTION_KEY = "0".repeat(64);

// These rules need no database, and loading the real one would start migrations.
const dbPath = require.resolve("../src/config/mysql.db");
require.cache[dbPath] = {
  id: dbPath,
  filename: dbPath,
  loaded: true,
  exports: { getMySqlPromiseConnection: async () => assert.fail("no database in this test") },
};
const { pointsForDiscount } = require("../src/services/loyalty.service");
const { chooseComboOptions } = require("../src/services/online_ordering.service");

const settings = { dollar_value_per_point: 0.01, min_points_to_redeem: 100, max_discount_percentage: 50 };

test("points pay for part of the order", () => {
  assert.deepStrictEqual(pointsForDiscount(settings, { balance: 500, requested: 300, payable: 20 }), {
    points: 300,
    discount: 3,
  });
});

test("only the points needed for the discount limit are taken", () => {
  assert.deepStrictEqual(pointsForDiscount(settings, { balance: 5000, requested: 5000, payable: 10 }), {
    points: 500,
    discount: 5,
  });
});

test("never more points than the customer has, and none below the minimum", () => {
  assert.strictEqual(pointsForDiscount(settings, { balance: 200, requested: 900, payable: 50 }).points, 200);
  assert.deepStrictEqual(pointsForDiscount(settings, { balance: 99, requested: 99, payable: 50 }), {
    points: 0,
    discount: 0,
  });
});

const combo = { title: "Lunch Set" };
const groups = [
  {
    min_select: 1,
    max_select: 1,
    options: [
      { id: 1, title: "Rice", extra_price: 0 },
      { id: 2, title: "Pasta", variant_title: "Large", extra_price: 1.5 },
      { id: 3, title: "Soup", extra_price: 0, is_sold_out: 1 },
    ],
  },
];

test("a set menu keeps the chosen dish and its extra price", () => {
  assert.deepStrictEqual(chooseComboOptions(combo, groups, [2]), [
    { option_id: 2, title: "Pasta (Large)", extra_price: 1.5 },
  ]);
});

test("a set menu with a missing, extra or sold out choice is refused", () => {
  assert.throws(() => chooseComboOptions(combo, groups, []), { statusCode: 400 });
  assert.throws(() => chooseComboOptions(combo, groups, [1, 2]), { statusCode: 400 });
  assert.throws(() => chooseComboOptions(combo, groups, [3]), { statusCode: 409 });
});
