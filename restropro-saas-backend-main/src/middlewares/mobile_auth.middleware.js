/**
 * Tenant resolution and Customer JWT auth middleware for White-Label Mobile API.
 * Enforces strict tenant isolation: a customer token issued for Tenant A can
 * never access Tenant B's routes or orders.
 */
const jsonwebtoken = require("jsonwebtoken");
const { CONFIG } = require("../config");
const { getTenantIdFromQRCode } = require("../services/settings.service");
const { getMySqlPromiseConnection } = require("../config/mysql.db");

const CUSTOMER_JWT_ISSUER = "bongpos-mobile-customer";
const CUSTOMER_JWT_EXPIRY = process.env.MOBILE_CUSTOMER_JWT_EXPIRY || "30d";

exports.signCustomerToken = ({ tenantId, phone, name }) =>
  jsonwebtoken.sign(
    {
      type: "customer_mobile",
      tenant_id: Number(tenantId),
      phone: String(phone),
      name: name || null,
    },
    CONFIG.JWT_SECRET,
    {
      expiresIn: CUSTOMER_JWT_EXPIRY,
      issuer: CUSTOMER_JWT_ISSUER,
    }
  );

exports.verifyCustomerToken = (token) => {
  const decoded = jsonwebtoken.verify(token, CONFIG.JWT_SECRET, {
    issuer: CUSTOMER_JWT_ISSUER,
  });
  if (!decoded || decoded.type !== "customer_mobile" || !decoded.tenant_id || !decoded.phone) {
    throw new Error("Invalid customer token");
  }
  return decoded;
};

/**
 * Resolve `:storeCode` (either `store_details.unique_qr_code` or `store_details.unique_id`
 * or numeric `tenant_id` in dev) into `req.mobileTenantId`.
 */
exports.resolveMobileTenant = async (req, res, next) => {
  try {
    const storeCode = String(req.params.storeCode || "").trim();
    if (!storeCode) {
      return res.status(400).json({ success: false, message: "Store code is required." });
    }

    let tenantId = await getTenantIdFromQRCode(storeCode);

    if (!tenantId) {
      const conn = await getMySqlPromiseConnection();
      try {
        const [rows] = await conn.query(
          `SELECT tenant_id FROM store_details
           WHERE unique_id = ? OR CAST(tenant_id AS CHAR) = ?
           LIMIT 1`,
          [storeCode, storeCode]
        );
        tenantId = rows[0]?.tenant_id || null;
      } finally {
        conn.release();
      }
    }

    if (!tenantId) {
      return res.status(404).json({ success: false, message: "Restaurant not found." });
    }

    req.mobileTenantId = Number(tenantId);
    req.storeCode = storeCode;
    return next();
  } catch (error) {
    console.error("[mobile_auth] resolveMobileTenant error:", error);
    return res.status(500).json({ success: false, message: "Could not resolve restaurant." });
  }
};

/** Set `req.customer` when a valid token for this store is sent; guests pass too. */
exports.optionalCustomerAuth = (req, res, next) => {
  if (!req.headers.authorization) return next();
  return exports.requireCustomerAuth(req, res, next);
};

/**
 * Require a valid Customer Bearer JWT bound to `req.mobileTenantId`.
 */
exports.requireCustomerAuth = (req, res, next) => {
  try {
    const authHeader = String(req.headers.authorization || "");
    const token = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : null;
    if (!token) {
      return res.status(401).json({
        success: false,
        code: "CUSTOMER_AUTH_REQUIRED",
        message: "Please verify your phone number to continue.",
      });
    }

    const decoded = exports.verifyCustomerToken(token);
    if (Number(decoded.tenant_id) !== Number(req.mobileTenantId)) {
      return res.status(403).json({
        success: false,
        code: "TENANT_MISMATCH",
        message: "Session does not belong to this restaurant.",
      });
    }

    req.customer = {
      tenantId: Number(decoded.tenant_id),
      phone: String(decoded.phone),
      name: decoded.name || null,
    };
    return next();
  } catch (err) {
    return res.status(401).json({
      success: false,
      code: "INVALID_CUSTOMER_TOKEN",
      message: "Your session has expired. Please verify your phone number again.",
    });
  }
};
