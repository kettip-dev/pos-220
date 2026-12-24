/**
 * Online Ordering & Delivery Service for White-Label Customer Mobile App.
 *
 * Covers:
 * - Store online ordering settings (hours, delivery radius, fee tiers, payment provider)
 * - Operating hours evaluation & scheduled slot generation (UTC+7 Cambodia)
 * - Haversine distance & delivery fee calculation
 * - Authoritative server-side cart quote (menu prices, variants, addons, taxes, stock)
 * - Customer phone verification (Telegram Gateway, then the store's PlasGate SMS, then a dev code)
 * - Saved customer addresses & FCM device tokens
 * - Online order creation, ABA PayWay / COD checkout, POS approval -> KDS bridge
 * - Real-time status sync (Kitchen -> Customer Socket.IO + FCM Push)
 */
const crypto = require("crypto");
const { getMySqlPromiseConnection } = require("../config/mysql.db");
const { getMessaging } = require("../config/firebase");
const { encrypt, decrypt } = require("../utils/crypto");
const { normalizePhone, findCustomerPhone, phoneLookupVariants } = require("../utils/phone");
const { sendTenantSms } = require("./sms.service");
const { sendTelegramCode, reportTelegramCodeEntered } = require("./telegram_gateway.service");
const { getStoreSettingDB } = require("./settings.service");
const { createOrderDB } = require("./pos.service");
const { getOrSetCache } = require("../utils/cache.util");
const { getPaymentGateway, listPaymentGateways } = require("./payment_gateways");
const { getComboGroupsDB } = require("./combo.service");
const {
  calculateDiscountsTx,
  calculatePointsDB,
  holdPointsTx,
  releasePointsDB,
  retakePointsAfterLatePaymentDB,
  settleOnlineOrderDB,
} = require("./online_order_benefits.service");
const { normalizeBanners, deleteUnusedBannerImages } = require("./mobile_banners.service");

const DEFAULT_DELIVERY_FEE_TIERS = [
  { max_km: 2, fee: 0 },
  { max_km: 5, fee: 1.5 },
  { max_km: 10, fee: 2.5 },
];

const DEFAULT_OPERATING_HOURS = {
  mon: { enabled: true, open: "08:00", close: "22:00" },
  tue: { enabled: true, open: "08:00", close: "22:00" },
  wed: { enabled: true, open: "08:00", close: "22:00" },
  thu: { enabled: true, open: "08:00", close: "22:00" },
  fri: { enabled: true, open: "08:00", close: "22:00" },
  sat: { enabled: true, open: "08:00", close: "22:00" },
  sun: { enabled: true, open: "08:00", close: "22:00" },
};

const DAY_KEYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
const UTC_OFFSET_HOURS = 7; // Cambodia (Asia/Phnom_Penh, UTC+7)

const safeParseJson = (val, fallback) => {
  if (val === null || val === undefined) return fallback;
  if (typeof val === "object") return val;
  try {
    return JSON.parse(val);
  } catch {
    return fallback;
  }
};

const roundMoney = (n) => Math.round((Number(n || 0) + Number.EPSILON) * 100) / 100;

const sealJson = (obj) => {
  if (!obj || Object.keys(obj).length === 0) return null;
  return JSON.stringify(encrypt(JSON.stringify(obj)));
};

const openJson = (stored) => {
  if (!stored) return {};
  try {
    return JSON.parse(decrypt(JSON.parse(stored)));
  } catch (err) {
    console.error("[online_ordering] failed to decrypt payment credentials:", err.message);
    return {};
  }
};

const hashOtp = (tenantId, phone, code) =>
  crypto.createHash("sha256").update(`${tenantId}:${phone}:${code}`).digest("hex");

/** Current time shifted into Cambodia UTC+7 components. */
const getCambodiaNow = (baseDate = new Date()) => {
  const shifted = new Date(baseDate.getTime() + UTC_OFFSET_HOURS * 60 * 60 * 1000);
  return {
    year: shifted.getUTCFullYear(),
    month: shifted.getUTCMonth(), // 0-indexed
    day: shifted.getUTCDate(),
    dayKey: DAY_KEYS[shifted.getUTCDay()],
    hours: shifted.getUTCHours(),
    minutes: shifted.getUTCMinutes(),
    minutesOfDay: shifted.getUTCHours() * 60 + shifted.getUTCMinutes(),
    shiftedDate: shifted,
  };
};

const parseHHMM = (str) => {
  const m = String(str || "").match(/^(\d{1,2}):(\d{2})$/);
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (h < 0 || h > 23 || min < 0 || min > 59) return null;
  return h * 60 + min;
};

/** Haversine distance in kilometers between two GPS points. */
const calculateDistanceKm = (lat1, lng1, lat2, lng2) => {
  const toRad = (deg) => (Number(deg) * Math.PI) / 180;
  const R = 6371;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) * Math.sin(dLng / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return Math.round(R * c * 100) / 100;
};
exports.calculateDistanceKm = calculateDistanceKm;

const resolveDeliveryFee = (distanceKm, tiers, maxRadiusKm) => {
  const maxR = Number(maxRadiusKm || 10);
  if (distanceKm > maxR) {
    return { deliverable: false, fee: null, reason: `Address is ${distanceKm.toFixed(1)} km away (max delivery radius is ${maxR} km).` };
  }
  const sorted = (Array.isArray(tiers) && tiers.length > 0 ? tiers : DEFAULT_DELIVERY_FEE_TIERS)
    .map((t) => ({ max_km: Number(t.max_km || 0), fee: roundMoney(t.fee || 0) }))
    .filter((t) => t.max_km > 0)
    .sort((a, b) => a.max_km - b.max_km);

  for (const tier of sorted) {
    if (distanceKm <= tier.max_km) {
      return { deliverable: true, fee: tier.fee, matchedTier: tier };
    }
  }
  const lastTier = sorted[sorted.length - 1];
  return { deliverable: true, fee: lastTier ? lastTier.fee : 0, matchedTier: lastTier || null };
};
exports.resolveDeliveryFee = resolveDeliveryFee;

/** Evaluate whether store is currently open for ASAP orders & compute upcoming scheduled slots. */
/** Closing time itself counts only for a pickup or delivery slot. */
const isOpenAt = (settings, date, { includeClosing = false } = {}) => {
  const at = getCambodiaNow(date);
  const cfg = (settings.operating_hours || DEFAULT_OPERATING_HOURS)[at.dayKey];
  const open = parseHHMM(cfg?.open);
  const close = parseHHMM(cfg?.close);
  if (!cfg?.enabled || open === null || close === null) return false;
  const beforeClosing = at.minutesOfDay < close || (includeClosing && at.minutesOfDay === close);
  return close >= open ? at.minutesOfDay >= open && beforeClosing : at.minutesOfDay >= open || beforeClosing;
};

const evaluateStoreAvailability = (settings, now = new Date()) => {
  const hoursMap = settings.operating_hours || DEFAULT_OPERATING_HOURS;
  const khNow = getCambodiaNow(now);
  const todayCfg = hoursMap[khNow.dayKey] || { enabled: false };
  const isWithinHours = isOpenAt(settings, now);

  const isAcceptingOrders = Boolean(settings.is_enabled) && !Boolean(settings.is_paused);
  const canOrderAsap = isAcceptingOrders && isWithinHours;

  // Build scheduled slots for today + next (max_schedule_days - 1) days
  const slotInterval = Math.max(5, Math.min(60, Number(settings.slot_interval_minutes || 15)));
  const prepLead = Math.max(5, Number(settings.prep_time_minutes || 20));
  const maxDays = Math.max(1, Math.min(7, Number(settings.max_schedule_days || 2)));
  const slots = [];

  for (let dayOffset = 0; dayOffset < maxDays; dayOffset++) {
    const targetShifted = new Date(
      Date.UTC(khNow.year, khNow.month, khNow.day + dayOffset, 0, 0, 0)
    );
    const dayKey = DAY_KEYS[targetShifted.getUTCDay()];
    const cfg = hoursMap[dayKey];
    if (!cfg || !cfg.enabled) continue;
    const oMin = parseHHMM(cfg.open);
    const cMin = parseHHMM(cfg.close);
    if (oMin === null || cMin === null || cMin <= oMin) continue;

    const minStart = dayOffset === 0
      ? Math.max(oMin + prepLead, Math.ceil((khNow.minutesOfDay + prepLead) / slotInterval) * slotInterval)
      : oMin + prepLead;

    const pad = (n) => String(n).padStart(2, "0");
    const dateStr = `${targetShifted.getUTCFullYear()}-${pad(targetShifted.getUTCMonth() + 1)}-${pad(
      targetShifted.getUTCDate()
    )}`;

    for (let m = minStart; m <= cMin; m += slotInterval) {
      const hh = Math.floor(m / 60);
      const mm = m % 60;
      const label = `${pad(hh)}:${pad(mm)}`;
      const isoLocal = `${dateStr}T${label}:00+07:00`;
      slots.push({
        date: dateStr,
        time: label,
        label: dayOffset === 0 ? `Today, ${label}` : `${dateStr} ${label}`,
        iso: isoLocal,
      });
    }
  }

  let closedMessage = null;
  if (!settings.is_enabled) {
    closedMessage = "Online ordering is currently unavailable.";
  } else if (settings.is_paused) {
    closedMessage = settings.pause_reason || "Kitchen is temporarily busy. Online orders are paused.";
  } else if (!isWithinHours) {
    closedMessage = todayCfg.enabled && todayCfg.open
      ? `Store is currently closed (Open ${todayCfg.open}–${todayCfg.close}). You can schedule an order for later.`
      : "Store is closed today. You can schedule an order for our next open day.";
  }

  return {
    isEnabled: Boolean(settings.is_enabled),
    isPaused: Boolean(settings.is_paused),
    pauseReason: settings.pause_reason || null,
    isOpenNow: isWithinHours,
    canOrderAsap,
    canSchedule: isAcceptingOrders && slots.length > 0,
    closedMessage,
    scheduledSlots: slots.slice(0, 64),
  };
};
exports.evaluateStoreAvailability = evaluateStoreAvailability;

// ============================================================================
// 1. Store Online Ordering Settings
// ============================================================================

const formatSettingsRow = (tenantId, row, { includeSecrets = false } = {}) => {
  const decryptedCreds = includeSecrets ? openJson(row?.payment_credentials_enc) : null;
  const maskedCreds = openJson(row?.payment_credentials_enc);

  return {
    tenant_id: Number(tenantId),
    is_enabled: Boolean(row?.is_enabled),
    is_paused: Boolean(row?.is_paused),
    pause_reason: row?.pause_reason || "",
    auto_accept_to_kitchen: Boolean(row?.auto_accept_to_kitchen),
    pickup_enabled: row ? Boolean(row.pickup_enabled) : true,
    delivery_enabled: row ? Boolean(row.delivery_enabled) : true,
    prep_time_minutes: Number(row?.prep_time_minutes ?? 20),
    slot_interval_minutes: Number(row?.slot_interval_minutes ?? 15),
    max_schedule_days: Number(row?.max_schedule_days ?? 2),
    store_lat: row?.store_lat !== null && row?.store_lat !== undefined ? Number(row.store_lat) : null,
    store_lng: row?.store_lng !== null && row?.store_lng !== undefined ? Number(row.store_lng) : null,
    max_delivery_radius_km: Number(row?.max_delivery_radius_km ?? 10),
    min_order_amount: Number(row?.min_order_amount ?? 0),
    delivery_fee_tiers: safeParseJson(row?.delivery_fee_tiers_json, DEFAULT_DELIVERY_FEE_TIERS),
    operating_hours: safeParseJson(row?.operating_hours_json, DEFAULT_OPERATING_HOURS),
    cod_enabled: row ? Boolean(row.cod_enabled) : true,
    online_payment_enabled: Boolean(row?.online_payment_enabled),
    payment_provider: row?.payment_provider || "aba_payway",
    payment_sandbox: row ? Boolean(row.payment_sandbox) : true,
    payment_merchant_id: maskedCreds?.merchant_id || "",
    payment_base_url: maskedCreds?.base_url || "",
    has_payment_api_key: Boolean(maskedCreds?.api_key),
    ...(includeSecrets ? { payment_credentials: decryptedCreds } : {}),
    brand_primary_color: row?.brand_primary_color || "#E11D48",
    brand_banner_url: row?.brand_banner_url || "",
    banners: safeParseJson(row?.banners_json, []),
    available_payment_gateways: listPaymentGateways(),
  };
};

exports.getOnlineOrderingSettingsDB = async (tenantId, { includeSecrets = false } = {}) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [rows] = await conn.query(
      `SELECT * FROM store_online_ordering_settings WHERE tenant_id = ? LIMIT 1`,
      [tenantId]
    );
    return formatSettingsRow(tenantId, rows[0] || null, { includeSecrets });
  } finally {
    conn.release();
  }
};

exports.upsertOnlineOrderingSettingsDB = async (tenantId, data = {}) => {
  let removedBanners;
  const conn = await getMySqlPromiseConnection();
  try {
    const [existingRows] = await conn.query(
      `SELECT * FROM store_online_ordering_settings WHERE tenant_id = ? LIMIT 1`,
      [tenantId]
    );
    const existing = existingRows[0] || null;
    const existingCreds = openJson(existing?.payment_credentials_enc);

    // Merge credentials: keep stored api_key if omitted/blank so admin UI doesn't wipe secrets
    const nextCreds = {
      merchant_id:
        data.payment_merchant_id !== undefined
          ? String(data.payment_merchant_id || "").trim()
          : existingCreds.merchant_id || "",
      api_key:
        data.payment_api_key && String(data.payment_api_key).trim() !== ""
          ? String(data.payment_api_key).trim()
          : existingCreds.api_key || "",
      base_url:
        data.payment_base_url !== undefined
          ? String(data.payment_base_url || "").trim()
          : existingCreds.base_url || "",
    };

    const tiers = Array.isArray(data.delivery_fee_tiers)
      ? data.delivery_fee_tiers
          .map((t) => ({ max_km: Number(t.max_km || 0), fee: roundMoney(t.fee || 0) }))
          .filter((t) => t.max_km > 0)
          .sort((a, b) => a.max_km - b.max_km)
      : safeParseJson(existing?.delivery_fee_tiers_json, DEFAULT_DELIVERY_FEE_TIERS);

    const hours =
      data.operating_hours && typeof data.operating_hours === "object"
        ? data.operating_hours
        : safeParseJson(existing?.operating_hours_json, DEFAULT_OPERATING_HOURS);

    const oldBanners = safeParseJson(existing?.banners_json, []);
    const banners = data.banners !== undefined ? normalizeBanners(tenantId, data.banners) : oldBanners;
    removedBanners = () => deleteUnusedBannerImages(tenantId, oldBanners, banners);

    // Left out keeps the saved position (the database returns it as text); empty clears it.
    const coordinate = (key) => {
      const value = data[key] === undefined ? existing?.[key] : data[key];
      return value === "" || value === null || value === undefined ? null : Number(value);
    };
    const storeLat = coordinate("store_lat");
    const storeLng = coordinate("store_lng");

    await conn.query(
      `INSERT INTO store_online_ordering_settings (
        tenant_id, is_enabled, is_paused, pause_reason, auto_accept_to_kitchen,
        pickup_enabled, delivery_enabled, prep_time_minutes, slot_interval_minutes,
        max_schedule_days, store_lat, store_lng, max_delivery_radius_km,
        min_order_amount, delivery_fee_tiers_json, operating_hours_json,
        cod_enabled, online_payment_enabled, payment_provider, payment_sandbox,
        payment_credentials_enc, brand_primary_color, brand_banner_url, banners_json
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON DUPLICATE KEY UPDATE
        is_enabled = VALUES(is_enabled),
        is_paused = VALUES(is_paused),
        pause_reason = VALUES(pause_reason),
        auto_accept_to_kitchen = VALUES(auto_accept_to_kitchen),
        pickup_enabled = VALUES(pickup_enabled),
        delivery_enabled = VALUES(delivery_enabled),
        prep_time_minutes = VALUES(prep_time_minutes),
        slot_interval_minutes = VALUES(slot_interval_minutes),
        max_schedule_days = VALUES(max_schedule_days),
        store_lat = VALUES(store_lat),
        store_lng = VALUES(store_lng),
        max_delivery_radius_km = VALUES(max_delivery_radius_km),
        min_order_amount = VALUES(min_order_amount),
        delivery_fee_tiers_json = VALUES(delivery_fee_tiers_json),
        operating_hours_json = VALUES(operating_hours_json),
        cod_enabled = VALUES(cod_enabled),
        online_payment_enabled = VALUES(online_payment_enabled),
        payment_provider = VALUES(payment_provider),
        payment_sandbox = VALUES(payment_sandbox),
        payment_credentials_enc = VALUES(payment_credentials_enc),
        brand_primary_color = VALUES(brand_primary_color),
        brand_banner_url = VALUES(brand_banner_url),
        banners_json = VALUES(banners_json)`,
      [
        tenantId,
        data.is_enabled !== undefined ? (data.is_enabled ? 1 : 0) : existing?.is_enabled ? 1 : 0,
        data.is_paused !== undefined ? (data.is_paused ? 1 : 0) : existing?.is_paused ? 1 : 0,
        data.pause_reason !== undefined ? String(data.pause_reason || "").slice(0, 255) || null : existing?.pause_reason ?? null,
        data.auto_accept_to_kitchen !== undefined
          ? data.auto_accept_to_kitchen ? 1 : 0
          : existing?.auto_accept_to_kitchen ? 1 : 0,
        data.pickup_enabled !== undefined ? (data.pickup_enabled ? 1 : 0) : existing ? existing.pickup_enabled : 1,
        data.delivery_enabled !== undefined ? (data.delivery_enabled ? 1 : 0) : existing ? existing.delivery_enabled : 1,
        Math.max(5, Math.min(180, Number(data.prep_time_minutes ?? existing?.prep_time_minutes ?? 20))),
        Math.max(5, Math.min(60, Number(data.slot_interval_minutes ?? existing?.slot_interval_minutes ?? 15))),
        Math.max(1, Math.min(7, Number(data.max_schedule_days ?? existing?.max_schedule_days ?? 2))),
        Number.isFinite(storeLat) ? storeLat : null,
        Number.isFinite(storeLng) ? storeLng : null,
        Math.max(0.5, Math.min(100, Number(data.max_delivery_radius_km ?? existing?.max_delivery_radius_km ?? 10))),
        Math.max(0, roundMoney(data.min_order_amount ?? existing?.min_order_amount ?? 0)),
        JSON.stringify(tiers),
        JSON.stringify(hours),
        data.cod_enabled !== undefined ? (data.cod_enabled ? 1 : 0) : existing ? existing.cod_enabled : 1,
        data.online_payment_enabled !== undefined
          ? data.online_payment_enabled ? 1 : 0
          : existing?.online_payment_enabled ? 1 : 0,
        String(data.payment_provider || existing?.payment_provider || "aba_payway").slice(0, 40),
        data.payment_sandbox !== undefined ? (data.payment_sandbox ? 1 : 0) : existing ? existing.payment_sandbox : 1,
        sealJson(nextCreds),
        String(data.brand_primary_color || existing?.brand_primary_color || "#E11D48").slice(0, 20),
        data.brand_banner_url !== undefined
          ? String(data.brand_banner_url || "").slice(0, 512) || null
          : existing?.brand_banner_url ?? null,
        JSON.stringify(banners),
      ]
    );
  } finally {
    conn.release();
  }

  await removedBanners();
  return exports.getOnlineOrderingSettingsDB(tenantId);
};

exports.setOnlineOrderingPauseDB = async (tenantId, isPaused, pauseReason = null) => {
  const existing = await exports.getOnlineOrderingSettingsDB(tenantId);
  return exports.upsertOnlineOrderingSettingsDB(tenantId, {
    ...existing,
    is_paused: Boolean(isPaused),
    pause_reason: isPaused ? (pauseReason || "Temporarily paused by store") : "",
  });
};

// ============================================================================
// 2. Customer Phone OTP Auth & FCM Devices
// ============================================================================

const OTP_TTL_SECONDS = 5 * 60;
const OTP_RESEND_SECONDS = 60;
const OTP_MAX_PER_HOUR = 5;

exports.requestCustomerOtpDB = async (tenantId, rawPhone) => {
  const phone = normalizePhone(rawPhone);
  if (!phone || phone.replace(/\D/g, "").length < 8) {
    const err = new Error("Please enter a valid phone number.");
    err.statusCode = 400;
    throw err;
  }

  const code = String(crypto.randomInt(100000, 1000000));
  const codeHash = hashOtp(tenantId, phone, code);
  const expiresAt = new Date(Date.now() + OTP_TTL_SECONDS * 1000);

  const conn = await getMySqlPromiseConnection();
  let otpId;
  try {
    // Every delivered code costs money, so limit how often one number can ask.
    const [[recent]] = await conn.query(
      `SELECT COUNT(*) AS sent_last_hour,
              TIMESTAMPDIFF(SECOND, MAX(created_at), NOW()) AS seconds_since_last
       FROM customer_otp_codes
       WHERE tenant_id = ? AND phone = ? AND created_at > NOW() - INTERVAL 1 HOUR`,
      [tenantId, phone]
    );
    if (Number(recent.sent_last_hour) >= OTP_MAX_PER_HOUR) {
      const err = new Error("Too many codes requested for this number. Please try again in an hour.");
      err.statusCode = 429;
      throw err;
    }
    if (recent.seconds_since_last !== null && Number(recent.seconds_since_last) < OTP_RESEND_SECONDS) {
      const wait = OTP_RESEND_SECONDS - Number(recent.seconds_since_last);
      const err = new Error(`Please wait ${wait} seconds before asking for a new code.`);
      err.statusCode = 429;
      throw err;
    }

    const [inserted] = await conn.query(
      `INSERT INTO customer_otp_codes (tenant_id, phone, code_hash, expires_at)
       VALUES (?, ?, ?, ?)`,
      [tenantId, phone, codeHash, expiresAt]
    );
    otpId = inserted.insertId;
  } finally {
    conn.release();
  }

  // Telegram first; the store's own SMS account is the backup when it has one.
  let channel = "telegram";
  const telegram = await sendTelegramCode(phone, code, OTP_TTL_SECONDS);
  let sent = telegram.status === "sent";
  if (!sent) {
    channel = "sms";
    const store = await getStoreSettingDB(tenantId);
    const sms = await sendTenantSms(
      tenantId,
      phone,
      `${store?.store_name || "Our Restaurant"}: Your verification code is ${code}. It expires in 5 minutes.`
    );
    sent = sms.status === "sent";
  }

  const isDev = process.env.NODE_ENV !== "production";
  const conn2 = await getMySqlPromiseConnection();
  try {
    if (sent && telegram.requestId) {
      await conn2.query(`UPDATE customer_otp_codes SET provider_request_id = ? WHERE id = ? AND tenant_id = ?`, [
        telegram.requestId,
        otpId,
        tenantId,
      ]);
    } else if (!sent && !isDev) {
      // Nothing reached the customer: don't count it against their limit.
      await conn2.query(`DELETE FROM customer_otp_codes WHERE id = ? AND tenant_id = ?`, [otpId, tenantId]);
    }
  } finally {
    conn2.release();
  }

  if (!sent && !isDev) {
    const err = new Error(
      telegram.status === "failed" && /PHONE/i.test(telegram.error || "")
        ? "We couldn't reach this number on Telegram. Check the number, or use one that has Telegram."
        : "We couldn't send your code right now. Please try again in a moment."
    );
    err.statusCode = 502;
    throw err;
  }

  return {
    phone,
    expiresInSeconds: OTP_TTL_SECONDS,
    resendInSeconds: OTP_RESEND_SECONDS,
    channel: sent ? channel : "dev",
    ...(sent ? {} : { devOtp: code }),
  };
};

/** Find this phone's POS customer row under the tenant, or create it. */
const linkCustomerRow = async (conn, tenantId, phone, customerName) => {
  const existingPhone = await findCustomerPhone(conn, phone, tenantId);
  let canonicalPhone = existingPhone || phone;
  let resolvedName = customerName ? String(customerName).trim().slice(0, 120) : null;

  if (existingPhone) {
    const [custRows] = await conn.query(
      `SELECT phone, name, email, is_member, customer_group_id
       FROM customers
       WHERE tenant_id = ? AND phone = ?
       LIMIT 1`,
      [tenantId, existingPhone]
    );
    const cust = custRows[0];
    if (resolvedName && (!cust?.name || cust.name === "Mobile Customer")) {
      await conn.query(
        `UPDATE customers SET name = ? WHERE tenant_id = ? AND phone = ?`,
        [resolvedName, tenantId, existingPhone]
      );
    } else {
      resolvedName = cust?.name || resolvedName || "Guest";
    }
  } else {
    const [defaultGroup] = await conn.query(
      `SELECT id FROM customer_groups WHERE tenant_id = ? AND is_default = 1 AND is_active = 1 LIMIT 1`,
      [tenantId]
    );
    const groupId = defaultGroup[0]?.id || null;
    resolvedName = resolvedName || "Mobile Customer";
    await conn.query(
      `INSERT INTO customers (phone, name, email, is_member, customer_group_id, tenant_id)
       VALUES (?, ?, NULL, 1, ?, ?)`,
      [canonicalPhone, resolvedName, groupId, tenantId]
    );
  }

  return { phone: canonicalPhone, name: resolvedName };
};

/** Customer record for a phone already verified at another branch of the same business. */
exports.linkVerifiedCustomerDB = async (tenantId, phone, name) => {
  const conn = await getMySqlPromiseConnection();
  try {
    return await linkCustomerRow(conn, tenantId, normalizePhone(phone), name);
  } finally {
    conn.release();
  }
};

exports.verifyCustomerOtpDB = async (tenantId, rawPhone, rawCode, customerName = null) => {
  const phone = normalizePhone(rawPhone);
  const code = String(rawCode || "").trim();
  if (!phone || !/^\d{6}$/.test(code)) {
    const err = new Error("Please enter a valid phone number and 6-digit code.");
    err.statusCode = 400;
    throw err;
  }

  const conn = await getMySqlPromiseConnection();
  try {
    await conn.beginTransaction();

    const [rows] = await conn.query(
      `SELECT id, code_hash, attempts, expires_at, consumed_at, provider_request_id
       FROM customer_otp_codes
       WHERE tenant_id = ? AND phone = ? AND consumed_at IS NULL
       ORDER BY id DESC
       LIMIT 1
       FOR UPDATE`,
      [tenantId, phone]
    );

    const otpRow = rows[0];
    if (!otpRow) {
      await conn.rollback();
      const err = new Error("No active verification code found. Please request a new code.");
      err.statusCode = 400;
      throw err;
    }

    if (new Date(otpRow.expires_at).getTime() < Date.now()) {
      await conn.rollback();
      const err = new Error("Verification code has expired. Please request a new code.");
      err.statusCode = 400;
      throw err;
    }

    if (Number(otpRow.attempts) >= 5) {
      await conn.rollback();
      const err = new Error("Too many failed attempts. Please request a new verification code.");
      err.statusCode = 429;
      throw err;
    }

    const expectedHash = hashOtp(tenantId, phone, code);
    if (otpRow.code_hash !== expectedHash) {
      await conn.query(
        `UPDATE customer_otp_codes SET attempts = attempts + 1 WHERE id = ? AND tenant_id = ?`,
        [otpRow.id, tenantId]
      );
      await conn.commit();
      const err = new Error("Incorrect verification code. Please try again.");
      err.statusCode = 401;
      throw err;
    }

    await conn.query(
      `UPDATE customer_otp_codes SET consumed_at = NOW() WHERE id = ? AND tenant_id = ?`,
      [otpRow.id, tenantId]
    );

    const customer = await linkCustomerRow(conn, tenantId, phone, customerName);
    await conn.commit();
    reportTelegramCodeEntered(otpRow.provider_request_id, code);
    return customer;
  } catch (err) {
    try { await conn.rollback(); } catch {}
    throw err;
  } finally {
    conn.release();
  }
};

exports.updateCustomerProfileDB = async (tenantId, phone, { name, email }) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const cleanName = name ? String(name).trim().slice(0, 120) : null;
    const cleanEmail = email !== undefined ? (String(email || "").trim().slice(0, 150) || null) : undefined;

    if (cleanName && cleanEmail !== undefined) {
      await conn.query(
        `UPDATE customers SET name = ?, email = ? WHERE tenant_id = ? AND phone = ?`,
        [cleanName, cleanEmail, tenantId, phone]
      );
    } else if (cleanName) {
      await conn.query(
        `UPDATE customers SET name = ? WHERE tenant_id = ? AND phone = ?`,
        [cleanName, tenantId, phone]
      );
    }

    const [rows] = await conn.query(
      `SELECT phone, name, email, is_member FROM customers WHERE tenant_id = ? AND phone = ? LIMIT 1`,
      [tenantId, phone]
    );
    return rows[0] || { phone, name: cleanName || "Guest", email: cleanEmail || null };
  } finally {
    conn.release();
  }
};

exports.registerCustomerFcmTokenDB = async (tenantId, customerPhone, fcmToken, platform = "android") => {
  if (!fcmToken || String(fcmToken).trim().length < 10) return;
  const conn = await getMySqlPromiseConnection();
  try {
    await conn.query(
      `INSERT INTO customer_devices (tenant_id, customer_phone, fcm_token, platform)
       VALUES (?, ?, ?, ?)
       ON DUPLICATE KEY UPDATE platform = VALUES(platform), updated_at = NOW()`,
      [tenantId, customerPhone, String(fcmToken).trim().slice(0, 512), String(platform || "android").slice(0, 20)]
    );
  } finally {
    conn.release();
  }
};

// ============================================================================
// 3. Saved Delivery Addresses
// ============================================================================

exports.getCustomerAddressesDB = async (tenantId, customerPhone) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [rows] = await conn.query(
      `SELECT id, label, address_text, landmark_note, lat, lng, is_default, created_at
       FROM customer_addresses
       WHERE tenant_id = ? AND customer_phone = ?
       ORDER BY is_default DESC, id DESC`,
      [tenantId, customerPhone]
    );
    return rows.map((r) => ({
      ...r,
      lat: Number(r.lat),
      lng: Number(r.lng),
      is_default: Boolean(r.is_default),
    }));
  } finally {
    conn.release();
  }
};

exports.createCustomerAddressDB = async (tenantId, customerPhone, payload) => {
  const lat = Number(payload.lat);
  const lng = Number(payload.lng);
  const addressText = String(payload.address_text || "").trim().slice(0, 500);
  if (!addressText || !Number.isFinite(lat) || !Number.isFinite(lng)) {
    const err = new Error("Address text and valid map coordinates (lat, lng) are required.");
    err.statusCode = 400;
    throw err;
  }

  const label = String(payload.label || "Home").trim().slice(0, 60) || "Home";
  const landmarkNote = payload.landmark_note ? String(payload.landmark_note).trim().slice(0, 255) : null;
  const isDefault = Boolean(payload.is_default);

  const conn = await getMySqlPromiseConnection();
  try {
    await conn.beginTransaction();
    if (isDefault) {
      await conn.query(
        `UPDATE customer_addresses SET is_default = 0 WHERE tenant_id = ? AND customer_phone = ?`,
        [tenantId, customerPhone]
      );
    }
    const [result] = await conn.query(
      `INSERT INTO customer_addresses
        (tenant_id, customer_phone, label, address_text, landmark_note, lat, lng, is_default)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      [tenantId, customerPhone, label, addressText, landmarkNote, lat, lng, isDefault ? 1 : 0]
    );
    await conn.commit();
    return {
      id: result.insertId,
      label,
      address_text: addressText,
      landmark_note: landmarkNote,
      lat,
      lng,
      is_default: isDefault,
    };
  } catch (err) {
    try { await conn.rollback(); } catch {}
    throw err;
  } finally {
    conn.release();
  }
};

exports.deleteCustomerAddressDB = async (tenantId, customerPhone, addressId) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [res] = await conn.query(
      `DELETE FROM customer_addresses WHERE id = ? AND tenant_id = ? AND customer_phone = ?`,
      [Number(addressId), tenantId, customerPhone]
    );
    return res.affectedRows > 0;
  } finally {
    conn.release();
  }
};

// ============================================================================
// 4. Server-Side Quote & Delivery Fee Calculation
// ============================================================================

/** The options picked for one combo, checked against each group's minimum and maximum. */
const chooseComboOptions = exports.chooseComboOptions = (menuItem, groups = [], optionIds = []) => {
  const wanted = (Array.isArray(optionIds) ? optionIds : []).map(Number);
  const chosen = [];
  for (const group of groups) {
    const picked = group.options.filter((o) => wanted.includes(Number(o.id)));
    if (picked.length < group.min_select || picked.length > group.max_select) {
      const err = new Error(`Please choose the items for "${menuItem.title}" again.`);
      err.statusCode = 400;
      throw err;
    }
    for (const o of picked) {
      if (Number(o.is_enabled) === 0 || Number(o.is_sold_out) === 1) {
        const err = new Error(`"${o.title}" is sold out or has insufficient stock.`);
        err.statusCode = 409;
        throw err;
      }
      chosen.push({
        option_id: Number(o.id),
        title: o.variant_title ? `${o.title} (${o.variant_title})` : o.title,
        extra_price: roundMoney(o.extra_price || 0),
      });
    }
  }
  return chosen;
};

exports.calculateOnlineOrderQuoteDB = async (
  tenantId,
  { items = [], fulfillmentType = "pickup", deliveryAddress = null, promoCode = null, redeemPoints = false, customerPhone = null }
) => {
  if (!Array.isArray(items) || items.length === 0) {
    const err = new Error("Cart is empty.");
    err.statusCode = 400;
    throw err;
  }

  const settings = await exports.getOnlineOrderingSettingsDB(tenantId);
  if (!settings.is_enabled) {
    const err = new Error("Online ordering is currently disabled for this restaurant.");
    err.statusCode = 403;
    throw err;
  }

  const safeFulfillment = fulfillmentType === "delivery" ? "delivery" : "pickup";
  if (safeFulfillment === "pickup" && !settings.pickup_enabled) {
    const err = new Error("Pickup ordering is disabled for this restaurant.");
    err.statusCode = 400;
    throw err;
  }
  if (safeFulfillment === "delivery" && !settings.delivery_enabled) {
    const err = new Error("Delivery ordering is disabled for this restaurant.");
    err.statusCode = 400;
    throw err;
  }

  const itemIds = [...new Set(items.map((i) => Number(i.item_id || i.id)).filter((n) => Number.isInteger(n) && n > 0))];
  if (itemIds.length === 0) {
    const err = new Error("No valid menu items in cart.");
    err.statusCode = 400;
    throw err;
  }

  const comboGroups = await getComboGroupsDB(tenantId, itemIds);

  let quote;
  const conn = await getMySqlPromiseConnection();
  try {
    const [menuRows] = await conn.query(
      `SELECT mi.id, mi.title, mi.price, mi.is_enabled, mi.is_sold_out, mi.stock_limit, mi.is_combo, mi.category,
              t.rate AS tax_rate, t.type AS tax_type
       FROM menu_items mi
       LEFT JOIN taxes t ON mi.tax_id = t.id AND t.tenant_id = mi.tenant_id
       WHERE mi.tenant_id = ? AND mi.id IN (?)`,
      [tenantId, itemIds]
    );

    const [variantRows] = await conn.query(
      `SELECT id, item_id, title, price
       FROM menu_item_variants
       WHERE tenant_id = ? AND item_id IN (?)`,
      [tenantId, itemIds]
    );

    const [addonRows] = await conn.query(
      `SELECT id, item_id, title, price, is_enabled
       FROM menu_item_addons
       WHERE tenant_id = ? AND item_id IN (?)`,
      [tenantId, itemIds]
    );

    const menuMap = new Map(menuRows.map((r) => [Number(r.id), r]));
    const variantMap = new Map(variantRows.map((r) => [Number(r.id), r]));
    const addonMap = new Map(addonRows.map((r) => [Number(r.id), r]));

    let subtotal = 0;
    let taxTotal = 0;
    const pricedItems = [];

    for (const raw of items) {
      const itemId = Number(raw.item_id || raw.id);
      const qty = Math.max(1, Math.min(99, parseInt(raw.quantity, 10) || 1));
      const menuItem = menuMap.get(itemId);
      if (!menuItem || Number(menuItem.is_enabled) === 0) {
        const err = new Error(`Menu item #${itemId} is no longer available.`);
        err.statusCode = 400;
        throw err;
      }
      if (Number(menuItem.is_sold_out) === 1 || (menuItem.stock_limit !== null && Number(menuItem.stock_limit) < qty)) {
        const err = new Error(`"${menuItem.title}" is sold out or has insufficient stock.`);
        err.statusCode = 409;
        throw err;
      }

      let basePrice = Number(menuItem.price || 0);
      let variantId = null;
      let variantTitle = null;
      if (raw.variant_id) {
        const v = variantMap.get(Number(raw.variant_id));
        if (!v || Number(v.item_id) !== itemId) {
          const err = new Error(`Invalid variant selected for "${menuItem.title}".`);
          err.statusCode = 400;
          throw err;
        }
        basePrice = Number(v.price || 0);
        variantId = Number(v.id);
        variantTitle = v.title;
      }

      const selectedAddons = [];
      let addonsSum = 0;
      const rawAddonIds = Array.isArray(raw.addon_ids)
        ? raw.addon_ids
        : Array.isArray(raw.addons)
        ? raw.addons.map((a) => (typeof a === "object" ? a.id : a))
        : [];
      for (const aId of rawAddonIds) {
        const addon = addonMap.get(Number(aId));
        if (!addon || Number(addon.item_id) !== itemId || Number(addon.is_enabled) === 0) continue;
        const aPrice = Number(addon.price || 0);
        addonsSum += aPrice;
        selectedAddons.push({ id: Number(addon.id), title: addon.title, price: roundMoney(aPrice) });
      }

      let comboChoices = null;
      if (Number(menuItem.is_combo) === 1) {
        comboChoices = chooseComboOptions(menuItem, comboGroups[itemId], raw.combo_option_ids);
        addonsSum += comboChoices.reduce((sum, c) => sum + c.extra_price, 0);
      }

      const unitPrice = roundMoney(basePrice + addonsSum);
      const lineTotal = roundMoney(unitPrice * qty);
      subtotal += lineTotal;

      const taxRate = Number(menuItem.tax_rate || 0);
      const taxType = String(menuItem.tax_type || "").toLowerCase();
      if (taxRate > 0 && taxType === "exclusive") {
        taxTotal += roundMoney((lineTotal * taxRate) / 100);
      }

      pricedItems.push({
        item_id: itemId,
        item_title: menuItem.title,
        variant_id: variantId,
        variant_title: variantTitle,
        unit_price: unitPrice,
        quantity: qty,
        line_total: lineTotal,
        addons: selectedAddons,
        combo: comboChoices,
        category_id: menuItem.category,
        notes: raw.notes ? String(raw.notes).trim().slice(0, 500) : null,
        tax_rate: taxRate,
        tax_type: taxType || null,
      });
    }

    subtotal = roundMoney(subtotal);
    taxTotal = roundMoney(taxTotal);

    if (subtotal < Number(settings.min_order_amount || 0)) {
      const err = new Error(
        `Minimum order amount is $${Number(settings.min_order_amount).toFixed(2)}.`
      );
      err.statusCode = 400;
      throw err;
    }

    let distanceKm = null;
    let deliveryFee = 0;
    let deliverable = true;
    let deliveryError = null;

    if (safeFulfillment === "delivery") {
      if (!deliveryAddress || !Number.isFinite(Number(deliveryAddress.lat)) || !Number.isFinite(Number(deliveryAddress.lng))) {
        const err = new Error("Delivery location pin (lat/lng) is required for delivery orders.");
        err.statusCode = 400;
        throw err;
      }
      if (settings.store_lat !== null && settings.store_lng !== null) {
        distanceKm = calculateDistanceKm(
          settings.store_lat,
          settings.store_lng,
          Number(deliveryAddress.lat),
          Number(deliveryAddress.lng)
        );
        const feeRes = resolveDeliveryFee(
          distanceKm,
          settings.delivery_fee_tiers,
          settings.max_delivery_radius_km
        );
        deliverable = feeRes.deliverable;
        deliveryFee = feeRes.deliverable ? feeRes.fee : 0;
        deliveryError = feeRes.reason || null;
      } else {
        // Fallback to first configured tier when store hasn't pinned its own coordinates yet
        const firstTier = (settings.delivery_fee_tiers || [])[0];
        deliveryFee = firstTier ? roundMoney(firstTier.fee) : 0;
      }
    }

    const discounts = await calculateDiscountsTx(conn, tenantId, {
      lines: pricedItems,
      fulfillmentType: safeFulfillment,
      promoCode,
      customerPhone,
    });
    const beforePoints = roundMoney(
      subtotal + taxTotal + deliveryFee - discounts.promotion_discount - discounts.group_discount
    );

    quote = {
      fulfillment_type: safeFulfillment,
      items: pricedItems,
      subtotal,
      tax_total: taxTotal,
      distance_km: distanceKm,
      delivery_fee: deliveryFee,
      deliverable,
      delivery_error: deliveryError,
      ...discounts,
      grand_total: beforePoints,
      min_order_amount: Number(settings.min_order_amount || 0),
    };
  } finally {
    conn.release();
  }

  const points = await calculatePointsDB(tenantId, { customerPhone, payable: quote.grand_total, redeem: redeemPoints });
  return { ...quote, points, grand_total: roundMoney(quote.grand_total - (points?.discount || 0)) };
};

// ============================================================================
// 5. Order Creation, Payments, POS Approval -> KDS, Notifications
// ============================================================================

const STATUS_NOTIFICATIONS = {
  pending_approval: {
    title: "Order Received",
    body: (o) => `Order ${o.order_number} has been received and is awaiting restaurant confirmation.`,
  },
  confirmed: {
    title: "Order Confirmed",
    body: (o) =>
      o.eta_minutes
        ? `Order ${o.order_number} is confirmed! Estimated time: ${o.eta_minutes} mins.`
        : `Order ${o.order_number} has been confirmed by the restaurant.`,
  },
  preparing: {
    title: "Preparing Your Order",
    body: (o) => `Our kitchen is now preparing order ${o.order_number}.`,
  },
  ready: {
    title: "Order Ready!",
    body: (o) =>
      o.fulfillment_type === "pickup"
        ? `Order ${o.order_number} is ready for pickup at the counter!`
        : `Order ${o.order_number} is packed and waiting for driver dispatch.`,
  },
  out_for_delivery: {
    title: "Out for Delivery",
    body: (o) =>
      o.driver_name
        ? `Order ${o.order_number} is on the way with ${o.driver_name}${o.driver_phone ? ` (${o.driver_phone})` : ""}.`
        : `Order ${o.order_number} is out for delivery!`,
  },
  delivered: {
    title: "Order Delivered",
    body: (o) => `Order ${o.order_number} has been delivered. Enjoy your meal!`,
  },
  completed: {
    title: "Order Completed",
    body: (o) => `Thank you for ordering with us! Order ${o.order_number} is complete.`,
  },
  rejected: {
    title: "Order Cancelled by Restaurant",
    body: (o) =>
      o.rejection_reason
        ? `Order ${o.order_number} was declined: ${o.rejection_reason}`
        : `Sorry, order ${o.order_number} could not be accepted.`,
  },
};

const notifyCustomerOnlineOrderStatus = async (io, tenantId, order) => {
  try {
    if (!order) return;

    // 1. Real-time Socket.IO event to customer order room & customer phone room
    if (io) {
      const payload = {
        onlineOrderId: order.id,
        orderNumber: order.order_number,
        status: order.status,
        paymentStatus: order.payment_status,
        etaMinutes: order.eta_minutes,
        driverName: order.driver_name,
        driverPhone: order.driver_phone,
        rejectionReason: order.rejection_reason,
        updatedAt: new Date().toISOString(),
      };
      io.to(`customer:${tenantId}:order:${order.id}`).emit("online_order_status", payload);
      io.to(`customer:${tenantId}:phone:${order.customer_phone}`).emit("online_order_status", payload);
    }

    // 2. Firebase Cloud Messaging (FCM) push to customer's mobile devices
    const template = STATUS_NOTIFICATIONS[order.status];
    if (!template) return;

    const conn = await getMySqlPromiseConnection();
    let tokens = [];
    try {
      const [rows] = await conn.query(
        `SELECT fcm_token FROM customer_devices WHERE tenant_id = ? AND customer_phone = ?`,
        [tenantId, order.customer_phone]
      );
      tokens = rows.map((r) => r.fcm_token).filter(Boolean);
    } finally {
      conn.release();
    }

    if (tokens.length === 0) return;

    const messaging = await getMessaging();
    if (!messaging) return;

    const resp = await messaging.sendEachForMulticast({
      tokens: [...new Set(tokens)],
      notification: {
        title: template.title,
        body: template.body(order),
      },
      data: {
        type: "ONLINE_ORDER_STATUS",
        onlineOrderId: String(order.id),
        orderNumber: String(order.order_number),
        status: String(order.status),
      },
      android: {
        priority: "high",
        notification: { channelId: "orders", sound: "default" },
      },
      apns: { payload: { aps: { sound: "default" } } },
    });

    // Clean up dead tokens
    const invalidTokens = [];
    resp.responses?.forEach((r, idx) => {
      if (!r.success && r.error?.code && /registration-token-not-registered|invalid-registration-token/.test(r.error.code)) {
        invalidTokens.push(tokens[idx]);
      }
    });
    if (invalidTokens.length > 0) {
      const cleanConn = await getMySqlPromiseConnection();
      try {
        await cleanConn.query(
          `DELETE FROM customer_devices WHERE tenant_id = ? AND fcm_token IN (?)`,
          [tenantId, invalidTokens]
        );
      } finally {
        cleanConn.release();
      }
    }
  } catch (err) {
    console.error("[online_ordering] customer notification error:", err.message);
  }
};
exports.notifyCustomerOnlineOrderStatus = notifyCustomerOnlineOrderStatus;

const hydrateOnlineOrders = async (conn, tenantId, orderRows) => {
  if (!orderRows || orderRows.length === 0) return [];
  const ids = orderRows.map((o) => o.id);
  const [itemRows] = await conn.query(
    `SELECT * FROM online_order_items WHERE tenant_id = ? AND online_order_id IN (?) ORDER BY id ASC`,
    [tenantId, ids]
  );

  const itemsByOrder = new Map();
  for (const item of itemRows) {
    const list = itemsByOrder.get(item.online_order_id) || [];
    list.push({
      ...item,
      unit_price: Number(item.unit_price),
      line_total: Number(item.line_total),
      tax_rate: Number(item.tax_rate || 0),
      addons: safeParseJson(item.addons_json, []),
      combo: safeParseJson(item.combo_json, null),
    });
    itemsByOrder.set(item.online_order_id, list);
  }

  return orderRows.map((o) => ({
    ...o,
    distance_km: o.distance_km !== null && o.distance_km !== undefined ? Number(o.distance_km) : null,
    delivery_fee: Number(o.delivery_fee || 0),
    subtotal: Number(o.subtotal || 0),
    tax_total: Number(o.tax_total || 0),
    grand_total: Number(o.grand_total || 0),
    promotion_discount: Number(o.promotion_discount || 0),
    group_discount: Number(o.group_discount || 0),
    points_discount: Number(o.points_discount || 0),
    applied_promotions: safeParseJson(o.applied_promotions_json, []),
    delivery_address: safeParseJson(o.delivery_address_json, null),
    payment_payload: safeParseJson(o.payment_payload_json, null),
    items: itemsByOrder.get(o.id) || [],
  }));
};

exports.getOnlineOrderByIdDB = async (tenantId, onlineOrderId, customerPhone = null) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const params = [tenantId, Number(onlineOrderId)];
    let where = `WHERE tenant_id = ? AND id = ?`;
    if (customerPhone) {
      where += ` AND customer_phone = ?`;
      params.push(customerPhone);
    }
    const [rows] = await conn.query(`SELECT * FROM online_orders ${where} LIMIT 1`, params);
    const hydrated = await hydrateOnlineOrders(conn, tenantId, rows);
    return hydrated[0] || null;
  } finally {
    conn.release();
  }
};

exports.getCustomerOnlineOrdersDB = async (tenantId, customerPhone, limit = 30) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [rows] = await conn.query(
      `SELECT * FROM online_orders
       WHERE tenant_id = ? AND customer_phone = ?
       ORDER BY id DESC
       LIMIT ?`,
      [tenantId, customerPhone, Math.min(100, Number(limit) || 30)]
    );
    return hydrateOnlineOrders(conn, tenantId, rows);
  } finally {
    conn.release();
  }
};

/** One customer's orders across several branches, newest first, labelled with the branch. */
exports.getCustomerOrdersAcrossBranchesDB = async (branches, customerPhone, limit = 50) => {
  const byTenant = new Map(branches.map((b) => [Number(b.tenant_id), b]));
  const conn = await getMySqlPromiseConnection();
  try {
    const [rows] = await conn.query(
      `SELECT * FROM online_orders
       WHERE tenant_id IN (?) AND customer_phone IN (?)
       ORDER BY created_at DESC, id DESC
       LIMIT ?`,
      [[...byTenant.keys()], phoneLookupVariants(customerPhone), Math.min(100, Number(limit) || 50)]
    );
    const hydrated = [];
    for (const tenantId of new Set(rows.map((r) => Number(r.tenant_id)))) {
      hydrated.push(...(await hydrateOnlineOrders(conn, tenantId, rows.filter((r) => Number(r.tenant_id) === tenantId))));
    }
    return hydrated
      .sort((a, b) => new Date(b.created_at) - new Date(a.created_at) || b.id - a.id)
      .map((o) => ({
        ...o,
        store_code: byTenant.get(Number(o.tenant_id)).store_code,
        store_name: byTenant.get(Number(o.tenant_id)).name,
      }));
  } finally {
    conn.release();
  }
};

exports.getPosOnlineOrdersDB = async (tenantId, { status = "active", limit = 60 } = {}) => {
  const conn = await getMySqlPromiseConnection();
  try {
    let where = `WHERE tenant_id = ?`;
    const params = [tenantId];

    if (status === "active") {
      where += ` AND status IN ('pending_approval', 'confirmed', 'preparing', 'ready', 'out_for_delivery')`;
    } else if (status === "pending") {
      where += ` AND status = 'pending_approval'`;
    } else if (status && status !== "all") {
      where += ` AND status = ?`;
      params.push(status);
    }

    params.push(Math.min(200, Number(limit) || 60));

    const [rows] = await conn.query(
      `SELECT * FROM online_orders ${where} ORDER BY FIELD(status, 'pending_approval', 'confirmed', 'preparing', 'ready', 'out_for_delivery', 'pending_payment', 'delivered', 'completed', 'rejected', 'cancelled'), id DESC LIMIT ?`,
      params
    );
    return hydrateOnlineOrders(conn, tenantId, rows);
  } finally {
    conn.release();
  }
};

const generateOrderNumber = () => {
  const kh = getCambodiaNow();
  const pad = (n) => String(n).padStart(2, "0");
  const datePart = `${kh.year}${pad(kh.month + 1)}${pad(kh.day)}`;
  const rand = crypto.randomInt(1000, 9999);
  return `ONL-${datePart}-${rand}`;
};

/**
 * Create a new Pickup or Delivery order from the Flutter app.
 */
exports.createOnlineOrderDB = async (
  io,
  tenantId,
  customer,
  {
    items,
    fulfillment_type = "pickup",
    schedule_type = "asap",
    scheduled_for = null,
    delivery_address = null,
    notes = null,
    payment_method = "cod",
    promo_code = null,
    redeem_points = false,
    expected_total = null,
    callbackBaseUrl = null,
  }
) => {
  const settings = await exports.getOnlineOrderingSettingsDB(tenantId, { includeSecrets: true });
  const availability = evaluateStoreAvailability(settings);

  if (!availability.isEnabled || availability.isPaused) {
    const err = new Error(availability.closedMessage || "Store is not accepting online orders right now.");
    err.statusCode = 403;
    throw err;
  }

  const safeScheduleType = schedule_type === "scheduled" ? "scheduled" : "asap";
  let parsedScheduledFor = null;
  if (safeScheduleType === "asap") {
    if (!availability.canOrderAsap) {
      const err = new Error(availability.closedMessage || "Store is currently closed. Please select a scheduled time slot.");
      err.statusCode = 400;
      throw err;
    }
  } else {
    const dt = new Date(scheduled_for);
    const maxDays = Math.max(1, Math.min(7, Number(settings.max_schedule_days || 2)));
    if (
      !scheduled_for ||
      Number.isNaN(dt.getTime()) ||
      dt.getTime() < Date.now() + 5 * 60 * 1000 ||
      dt.getTime() > Date.now() + maxDays * 24 * 60 * 60 * 1000 ||
      !isOpenAt(settings, dt, { includeClosing: true })
    ) {
      const err = new Error("Please select a valid future pickup/delivery time slot.");
      err.statusCode = 400;
      throw err;
    }
    parsedScheduledFor = dt;
  }

  const quote = await exports.calculateOnlineOrderQuoteDB(tenantId, {
    items,
    fulfillmentType: fulfillment_type,
    deliveryAddress: delivery_address,
    promoCode: promo_code,
    redeemPoints: Boolean(redeem_points),
    customerPhone: customer.phone,
  });

  // A price, offer or point balance changed since the customer saw the total.
  if (expected_total !== null && Math.abs(Number(expected_total) - quote.grand_total) > 0.009) {
    const err = new Error("The total has changed. Please check your order again.");
    err.statusCode = 409;
    throw err;
  }

  if (quote.fulfillment_type === "delivery" && !quote.deliverable) {
    const err = new Error(quote.delivery_error || "Address is outside the store's delivery radius.");
    err.statusCode = 400;
    throw err;
  }

  const normalizedMethod = String(payment_method || "cod").toLowerCase();
  const wantsOnlinePay = normalizedMethod === "online" || normalizedMethod === settings.payment_provider || normalizedMethod === "aba_payway";
  // Nothing left to pay (points covered it all), so there is nothing to scan.
  const isFree = quote.grand_total <= 0;
  const isOnlinePay = wantsOnlinePay && !isFree;
  if (isOnlinePay && !settings.online_payment_enabled) {
    const err = new Error("Online payment is not enabled for this restaurant.");
    err.statusCode = 400;
    throw err;
  }
  if (!isOnlinePay && !isFree && !settings.cod_enabled) {
    const err = new Error("Cash on Delivery / Pay on Pickup is not enabled for this restaurant.");
    err.statusCode = 400;
    throw err;
  }

  const resolvedMethod = isOnlinePay
    ? settings.payment_provider
    : quote.fulfillment_type === "pickup"
    ? "pay_on_pickup"
    : "cod";

  const initialStatus = isOnlinePay ? "pending_payment" : "pending_approval";
  const orderNumber = generateOrderNumber();

  const conn = await getMySqlPromiseConnection();
  let onlineOrderId;
  try {
    await conn.beginTransaction();

    const [orderRes] = await conn.query(
      `INSERT INTO online_orders (
        tenant_id, order_number, customer_phone, customer_name,
        fulfillment_type, schedule_type, scheduled_for, status,
        eta_minutes, delivery_address_json, distance_km, delivery_fee,
        subtotal, tax_total, grand_total, notes,
        payment_method, payment_status, payment_provider,
        promo_code, applied_promotions_json, promotion_discount,
        customer_group_id, customer_group_name, group_discount,
        points_redeemed, points_discount, points_held
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
      [
        tenantId,
        orderNumber,
        customer.phone,
        customer.name || "Mobile Customer",
        quote.fulfillment_type,
        safeScheduleType,
        parsedScheduledFor,
        initialStatus,
        settings.prep_time_minutes,
        quote.fulfillment_type === "delivery" ? JSON.stringify(delivery_address) : null,
        quote.distance_km,
        quote.delivery_fee,
        quote.subtotal,
        quote.tax_total,
        quote.grand_total,
        notes ? String(notes).trim().slice(0, 500) : null,
        resolvedMethod,
        isFree ? "paid" : "unpaid",
        isOnlinePay ? settings.payment_provider : null,
        quote.promo_code,
        quote.applied_promotions.length > 0 ? JSON.stringify(quote.applied_promotions) : null,
        quote.promotion_discount,
        quote.customer_group_id,
        quote.customer_group_name,
        quote.group_discount,
        quote.points?.points_used || 0,
        quote.points?.discount || 0,
        quote.points?.points_used > 0 ? 1 : 0,
      ]
    );
    onlineOrderId = orderRes.insertId;
    await holdPointsTx(conn, tenantId, { phone: customer.phone, points: quote.points?.points_used, orderNumber });

    await conn.query(
      `INSERT INTO online_order_items (
        online_order_id, tenant_id, item_id, item_title,
        variant_id, variant_title, unit_price, quantity,
        line_total, addons_json, notes, tax_rate, tax_type, combo_json
      ) VALUES ?`,
      [
        quote.items.map((it) => [
          onlineOrderId,
          tenantId,
          it.item_id,
          it.item_title,
          it.variant_id,
          it.variant_title,
          it.unit_price,
          it.quantity,
          it.line_total,
          it.addons.length > 0 ? JSON.stringify(it.addons) : null,
          it.notes,
          it.tax_rate,
          it.tax_type,
          it.combo ? JSON.stringify(it.combo) : null,
        ]),
      ]
    );

    await conn.commit();
  } catch (err) {
    try { await conn.rollback(); } catch {}
    throw err;
  } finally {
    conn.release();
  }

  let paymentSession = null;
  if (isOnlinePay) {
    const gateway = getPaymentGateway(settings.payment_provider);
    const createdOrder = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
    const callbackUrl = callbackBaseUrl
      ? `${callbackBaseUrl.replace(/\/+$/, "")}/api/v1/mobile/webhooks/${settings.payment_provider}`
      : null;

    paymentSession = await gateway.createPaymentSession({
      order: createdOrder,
      customer,
      credentials: settings.payment_credentials,
      sandbox: settings.payment_sandbox,
      callbackUrl,
    });

    const pConn = await getMySqlPromiseConnection();
    try {
      await pConn.query(
        `UPDATE online_orders
         SET payment_provider_ref = ?, payment_payload_json = ?
         WHERE id = ? AND tenant_id = ?`,
        [paymentSession.providerRef, JSON.stringify(paymentSession), onlineOrderId, tenantId]
      );
    } finally {
      pConn.release();
    }

    const order = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
    return { order, paymentSession };
  }

  // COD / Pay-on-Pickup: either auto-accept straight to Kitchen or notify POS Approval Queue
  if (settings.auto_accept_to_kitchen) {
    const approved = await exports.approveOnlineOrderDB(io, tenantId, onlineOrderId, {
      username: "Auto-Accept",
      etaMinutes: settings.prep_time_minutes,
    });
    return { order: approved.onlineOrder, paymentSession: null };
  }

  const order = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
  if (io) {
    io.to(String(tenantId)).emit("new_online_order", order);
  }
  await notifyCustomerOnlineOrderStatus(io, tenantId, order);
  return { order, paymentSession: null };
};

/**
 * Approve an incoming online order from POS (or auto-accept):
 * Creates a real POS `orders` ticket + `order_items` routed to Kitchen Display System (KDS).
 */
exports.approveOnlineOrderDB = async (io, tenantId, onlineOrderId, { username = "Staff", etaMinutes = null } = {}) => {
  const order = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
  if (!order) {
    const err = new Error("Online order not found.");
    err.statusCode = 404;
    throw err;
  }
  if (order.approved_order_id) {
    return { onlineOrder: order, posOrderId: order.approved_order_id };
  }
  if (!["pending_approval", "pending_payment"].includes(order.status)) {
    const err = new Error(`Order cannot be approved in status "${order.status}".`);
    err.statusCode = 400;
    throw err;
  }

  const deliveryType = order.fulfillment_type === "delivery" ? "delivery" : "takeaway";
  const paymentStatus = order.payment_status === "paid" ? "paid" : "pending";
  const cartItems = order.items.map((it) => ({
    id: it.item_id,
    title: it.item_title,
    variant_id: it.variant_id || null,
    price: it.unit_price,
    quantity: it.quantity,
    notes: [
      it.notes,
      order.schedule_type === "scheduled" && order.scheduled_for
        ? `Scheduled: ${new Date(order.scheduled_for).toISOString()}`
        : null,
    ]
      .filter(Boolean)
      .join(" | ") || null,
    addons_ids: (it.addons || []).map((a) => a.id).filter(Boolean),
    ...(it.combo ? { combo: { options: it.combo.map((c) => c.option_id) } } : {}),
  }));

  const posResult = await createOrderDB(
    tenantId,
    cartItems,
    deliveryType,
    "CUSTOMER",
    order.customer_phone,
    null, // tableId
    paymentStatus,
    null, // invoiceId
    username
  );

  const conn = await getMySqlPromiseConnection();
  try {
    await conn.query(
      `UPDATE orders SET online_order_id = ? WHERE id = ? AND tenant_id = ?`,
      [order.id, posResult.orderId, tenantId]
    );
    await conn.query(
      `UPDATE online_orders
       SET status = 'confirmed',
           approved_order_id = ?,
           approved_by = ?,
           approved_at = NOW(),
           eta_minutes = COALESCE(?, eta_minutes)
       WHERE id = ? AND tenant_id = ?`,
      [posResult.orderId, String(username || "Staff").slice(0, 120), etaMinutes ? Number(etaMinutes) : null, order.id, tenantId]
    );
  } finally {
    conn.release();
  }

  const updated = await exports.getOnlineOrderByIdDB(tenantId, order.id);

  if (io) {
    if (posResult.availabilityChanges?.length) {
      io.to(String(tenantId)).emit("menu_availability_update", { items: posResult.availabilityChanges });
    }
    io.to(String(tenantId)).emit("new_order", posResult.tokenNo);
    io.to(String(tenantId)).emit("order_update", {
      orderId: posResult.orderId,
      onlineOrderId: order.id,
      source: "online_order",
    });
    io.to(String(tenantId)).emit("online_order_updated", updated);
  }

  await notifyCustomerOnlineOrderStatus(io, tenantId, updated);
  return { onlineOrder: updated, posOrderId: posResult.orderId, tokenNo: posResult.tokenNo };
};

exports.rejectOnlineOrderDB = async (io, tenantId, onlineOrderId, { reason = "Declined by restaurant" } = {}) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [res] = await conn.query(
      `UPDATE online_orders
       SET status = 'rejected', rejection_reason = ?
       WHERE id = ? AND tenant_id = ? AND status IN ('pending_approval', 'pending_payment', 'confirmed')`,
      [String(reason || "Declined by restaurant").slice(0, 255), Number(onlineOrderId), tenantId]
    );
    if (res.affectedRows === 0) {
      const err = new Error("Order not found or cannot be rejected.");
      err.statusCode = 400;
      throw err;
    }
  } finally {
    conn.release();
  }

  await releasePointsDB(tenantId, onlineOrderId);
  const updated = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
  if (io) io.to(String(tenantId)).emit("online_order_updated", updated);
  await notifyCustomerOnlineOrderStatus(io, tenantId, updated);
  return updated;
};

/** Customer cancels their own order while the restaurant has not accepted it yet. */
exports.cancelOnlineOrderByCustomerDB = async (io, tenantId, onlineOrderId, customerPhone) => {
  const conn = await getMySqlPromiseConnection();
  try {
    const [res] = await conn.query(
      `UPDATE online_orders
       SET status = 'cancelled', rejection_reason = 'Cancelled by customer'
       WHERE id = ? AND tenant_id = ? AND customer_phone = ?
         AND status = 'pending_approval' AND (payment_status <> 'paid' OR grand_total = 0) AND approved_order_id IS NULL`,
      [Number(onlineOrderId), tenantId, customerPhone]
    );
    if (res.affectedRows === 0) {
      const err = new Error("This order can no longer be cancelled here. Please call the restaurant.");
      err.statusCode = 409;
      throw err;
    }
  } finally {
    conn.release();
  }

  await releasePointsDB(tenantId, onlineOrderId);
  const updated = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
  if (io) io.to(String(tenantId)).emit("online_order_updated", updated);
  await notifyCustomerOnlineOrderStatus(io, tenantId, updated);
  return updated;
};

/**
 * Remove what the app stored about a customer. The POS customer record, orders
 * and receipts stay: they are the restaurant's sales history.
 */
exports.deleteCustomerAppDataDB = async (tenantId, customerPhone) => {
  const conn = await getMySqlPromiseConnection();
  try {
    await conn.query(`DELETE FROM customer_addresses WHERE tenant_id = ? AND customer_phone = ?`, [tenantId, customerPhone]);
    await conn.query(`DELETE FROM customer_devices WHERE tenant_id = ? AND customer_phone = ?`, [tenantId, customerPhone]);
  } finally {
    conn.release();
  }
};

/** Best sellers of the last 30 days, most ordered first. */
exports.getPopularItemIdsDB = async (tenantId, limit = 10) =>
  getOrSetCache(`tenant:${tenantId}:mobile:popular`, 3600, async () => {
    const conn = await getMySqlPromiseConnection();
    try {
      const [rows] = await conn.query(
        `SELECT oi.item_id, SUM(oi.quantity) AS qty
         FROM orders o
         JOIN order_items oi ON oi.order_id = o.id AND oi.tenant_id = o.tenant_id
         WHERE o.tenant_id = ? AND o.date > NOW() - INTERVAL 30 DAY AND o.status <> 'cancelled' AND oi.item_id IS NOT NULL
         GROUP BY oi.item_id
         ORDER BY qty DESC
         LIMIT ?`,
        [tenantId, limit]
      );
      return rows.map((r) => Number(r.item_id));
    } finally {
      conn.release();
    }
  });

const ALLOWED_POS_STATUS_UPDATES = new Set([
  "confirmed",
  "preparing",
  "ready",
  "out_for_delivery",
  "delivered",
  "completed",
  "cancelled",
]);

exports.updateOnlineOrderStatusDB = async (
  io,
  tenantId,
  onlineOrderId,
  { status, etaMinutes, driverName, driverPhone, paymentStatus, session = null, username = null } = {}
) => {
  if (!ALLOWED_POS_STATUS_UPDATES.has(status)) {
    const err = new Error(`Invalid status: ${status}`);
    err.statusCode = 400;
    throw err;
  }

  // Handed over and paid: bill it first, so a failure leaves the order open to try again.
  if (status === "completed" || status === "delivered") {
    const order = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
    if (order && (paymentStatus === "paid" || (order.payment_status === "paid" && !paymentStatus))) {
      await settleOnlineOrderDB(tenantId, order, { session, username });
    }
  }

  const conn = await getMySqlPromiseConnection();
  try {
    const sets = ["status = ?"];
    const params = [status];

    if (etaMinutes !== undefined && etaMinutes !== null && etaMinutes !== "") {
      sets.push("eta_minutes = ?");
      params.push(Number(etaMinutes));
    }
    if (driverName !== undefined) {
      sets.push("driver_name = ?");
      params.push(String(driverName || "").trim().slice(0, 120) || null);
    }
    if (driverPhone !== undefined) {
      sets.push("driver_phone = ?");
      params.push(String(driverPhone || "").trim().slice(0, 40) || null);
    }
    if (paymentStatus && ["unpaid", "paid", "refunded"].includes(paymentStatus)) {
      sets.push("payment_status = ?");
      params.push(paymentStatus);
      if (paymentStatus === "paid") sets.push("paid_at = COALESCE(paid_at, NOW())");
    }

    params.push(Number(onlineOrderId), tenantId);

    const [res] = await conn.query(
      `UPDATE online_orders SET ${sets.join(", ")} WHERE id = ? AND tenant_id = ?`,
      params
    );
    if (res.affectedRows === 0) {
      const err = new Error("Online order not found.");
      err.statusCode = 404;
      throw err;
    }
  } finally {
    conn.release();
  }

  if (status === "cancelled") await releasePointsDB(tenantId, onlineOrderId);
  const updated = await exports.getOnlineOrderByIdDB(tenantId, onlineOrderId);
  if (io) io.to(String(tenantId)).emit("online_order_updated", updated);
  await notifyCustomerOnlineOrderStatus(io, tenantId, updated);
  return updated;
};

/**
 * Webhook / Sandbox payment confirmation handler.
 * Moves `pending_payment` order to `paid` and either auto-accepts to KDS or queues for POS approval.
 */
exports.handlePaymentWebhookDB = async (io, providerId, { body, headers, isSandboxSimulation = false, tenantIdHint = null }) => {
  const providerRef = String(body?.tran_id || body?.tranId || body?.providerRef || "").trim();
  if (!providerRef) {
    const err = new Error("Missing transaction reference.");
    err.statusCode = 400;
    throw err;
  }

  const conn = await getMySqlPromiseConnection();
  let orderRow = null;
  try {
    const sql = tenantIdHint
      ? `SELECT * FROM online_orders WHERE tenant_id = ? AND payment_provider = ? AND payment_provider_ref = ? LIMIT 1`
      : `SELECT * FROM online_orders WHERE payment_provider = ? AND payment_provider_ref = ? LIMIT 1`;
    const params = tenantIdHint ? [tenantIdHint, providerId, providerRef] : [providerId, providerRef];
    const [rows] = await conn.query(sql, params);
    orderRow = rows[0] || null;
  } finally {
    conn.release();
  }

  if (!orderRow) {
    const err = new Error("Matching online order not found for payment reference.");
    err.statusCode = 404;
    throw err;
  }

  const tenantId = Number(orderRow.tenant_id);
  const settings = await exports.getOnlineOrderingSettingsDB(tenantId, { includeSecrets: true });

  if (isSandboxSimulation) {
    if (!settings.payment_sandbox) {
      const err = new Error("Sandbox payment simulation is disabled in live mode.");
      err.statusCode = 403;
      throw err;
    }
  } else {
    const gateway = getPaymentGateway(providerId);
    const check = gateway.verifyWebhook({
      body,
      headers,
      credentials: settings.payment_credentials,
      sandbox: settings.payment_sandbox,
    });
    if (!check.verified) {
      const err = new Error(check.reason || "Webhook verification failed.");
      err.statusCode = 401;
      throw err;
    }
    if (!check.isPaid) {
      const failConn = await getMySqlPromiseConnection();
      try {
        await failConn.query(
          `UPDATE online_orders SET payment_status = 'failed' WHERE id = ? AND tenant_id = ?`,
          [orderRow.id, tenantId]
        );
      } finally {
        failConn.release();
      }
      return { paid: false, orderId: orderRow.id };
    }
  }

  // Idempotent: if already paid, return cleanly
  if (orderRow.payment_status === "paid") {
    const existing = await exports.getOnlineOrderByIdDB(tenantId, orderRow.id);
    return { paid: true, order: existing };
  }

  const uConn = await getMySqlPromiseConnection();
  try {
    await uConn.query(
      `UPDATE online_orders
       SET payment_status = 'paid',
           paid_at = NOW(),
           status = IF(status = 'pending_payment', 'pending_approval', status)
       WHERE id = ? AND tenant_id = ?`,
      [orderRow.id, tenantId]
    );
  } finally {
    uConn.release();
  }
  await retakePointsAfterLatePaymentDB(tenantId, orderRow.id);

  if (settings.auto_accept_to_kitchen) {
    const approved = await exports.approveOnlineOrderDB(io, tenantId, orderRow.id, {
      username: "Auto-Accept (Paid)",
      etaMinutes: settings.prep_time_minutes,
    });
    return { paid: true, order: approved.onlineOrder };
  }

  const updated = await exports.getOnlineOrderByIdDB(tenantId, orderRow.id);
  if (io) io.to(String(tenantId)).emit("new_online_order", updated);
  await notifyCustomerOnlineOrderStatus(io, tenantId, updated);
  return { paid: true, order: updated };
};

/**
 * Called fire-and-forget from `kitchen.controller.js` whenever KDS updates item statuses.
 * Automatically transitions linked `online_orders` from `confirmed` -> `preparing` -> `ready`.
 */
exports.syncOnlineOrderFromKitchenUpdate = async (io, tenantId, { orderId, orderItemIds, orderItemId, status } = {}) => {
  try {
    const conn = await getMySqlPromiseConnection();
    let targetOrderIds = [];
    try {
      if (orderId) {
        targetOrderIds = [Number(orderId)];
      } else {
        const ids = Array.isArray(orderItemIds)
          ? orderItemIds
          : orderItemId
          ? [Number(orderItemId)]
          : [];
        if (ids.length > 0) {
          const [rows] = await conn.query(
            `SELECT DISTINCT order_id FROM order_items WHERE tenant_id = ? AND id IN (?)`,
            [tenantId, ids]
          );
          targetOrderIds = rows.map((r) => Number(r.order_id));
        }
      }

      if (targetOrderIds.length === 0) return;

      const [linkedOrders] = await conn.query(
        `SELECT o.id AS pos_order_id, o.online_order_id, oo.status AS online_status
         FROM orders o
         JOIN online_orders oo ON oo.id = o.online_order_id AND oo.tenant_id = o.tenant_id
         WHERE o.tenant_id = ? AND o.id IN (?)`,
        [tenantId, targetOrderIds]
      );

      for (const link of linkedOrders) {
        if (!["confirmed", "preparing"].includes(link.online_status)) continue;

        let nextStatus = null;
        if (status === "preparing" && link.online_status === "confirmed") {
          nextStatus = "preparing";
        } else if (status === "completed") {
          const [[remaining]] = await conn.query(
            `SELECT COUNT(*) AS cnt
             FROM order_items
             WHERE tenant_id = ? AND order_id = ? AND status NOT IN ('completed', 'cancelled', 'delivered')`,
            [tenantId, link.pos_order_id]
          );
          if (Number(remaining?.cnt || 0) === 0) {
            nextStatus = "ready";
          } else if (link.online_status === "confirmed") {
            nextStatus = "preparing";
          }
        }

        if (nextStatus && nextStatus !== link.online_status) {
          await conn.query(
            `UPDATE online_orders SET status = ? WHERE id = ? AND tenant_id = ?`,
            [nextStatus, link.online_order_id, tenantId]
          );
          const refreshed = await exports.getOnlineOrderByIdDB(tenantId, link.online_order_id);
          if (io) io.to(String(tenantId)).emit("online_order_updated", refreshed);
          await notifyCustomerOnlineOrderStatus(io, tenantId, refreshed);
        }
      }
    } finally {
      conn.release();
    }
  } catch (err) {
    console.error("[online_ordering] kitchen sync error:", err.message);
  }
};
