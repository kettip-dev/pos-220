const {
  getInvoicesDB,
  getInvoiceOrdersDB,
  searchInvoicesDB,
  getInvoiceByIdDB,
  voidInvoiceDB,
  getOrderIdsForInvoiceDB,
} = require("../services/invoice.service");
const {
  getPrintSettingDB,
  getStoreSettingDB,
  getPaymentTypesDB,
  getServiceChargeDB,
} = require("../services/settings.service");
const { notifyVoidInvoice } = require("../services/notification.service");
const { refundInvoiceDB, getRefundableItemsDB, getInvoiceRefundsDB, REFUND_REASON_CODES } = require("../services/register.service");
const { hasScope, resolveManagerApproval } = require("../middlewares/register.middleware");
const { sendRegisterError } = require("./register.controller");
const { SCOPES } = require("../config/user.config");
const { recordInvoiceReprintDB } = require("../services/invoice_audit_log.service");
const { getOrCreateInvoicePublicTokenDB } = require("../services/public_receipt.service");

exports.getInvoicesInit = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;

    const [printSettings, storeSettings, paymentTypes] = await Promise.all([
      getPrintSettingDB(tenantId),
      getStoreSettingDB(tenantId),
      getPaymentTypesDB(false, tenantId),
    ]);

    return res.status(200).json({
      printSettings,
      storeSettings,
      paymentTypes
    });
  } catch (error) {
    console.error(error);
    return res.status(500).json({
      success: false,
      message: req.__("something_went_wrong_try_later"), // Translate message
    });
  }
};

/**
 * Business label for a consolidated row, from the scope the middleware already
 * resolved. No query, and nothing is added for a single business.
 */
const businessNameOf = (scope, tenantId) =>
  scope?.businessNames?.[tenantId] || `#${tenantId}`;

/**
 * Grouping key for an invoice.
 *
 * Invoice numbers are PER BUSINESS — `invoices` is keyed on (id, tenant_id) and
 * every tenant has its own row in `invoice_sequences`. So #1001 exists in each
 * business, and grouping consolidated rows by invoice_id alone would merge two
 * unrelated invoices into one. The owning business is therefore part of the key.
 */
const invoiceKey = (invoice) =>
  invoice.business_tenant_id != null
    ? `${invoice.business_tenant_id}:${invoice.invoice_id}`
    : String(invoice.invoice_id);

/**
 * Collapse the flat order-level rows into one entry per invoice, each carrying
 * its orders. Shared by the list and the search so they can never disagree
 * about how invoices are grouped.
 */
const groupInvoiceRows = (rows, scope) => {
  const invoices = [];
  // Keyed lookup rather than a linear findIndex per row: that was
  // O(rows x invoices), which shows once a list spans a whole business group.
  const indexByKey = new Map();

  for (const row of rows) {
    const {
      order_id,
      payment_status,
      token_no,
      business_tenant_id,
      ...invoiceFields
    } = row;

    const key = invoiceKey(row);

    if (!indexByKey.has(key)) {
      indexByKey.set(key, invoices.length);
      invoices.push({
        ...invoiceFields,
        // Present only when consolidating, so a single-business response stays
        // byte-identical to before Enterprise mode.
        ...(business_tenant_id != null
          ? {
            business: businessNameOf(scope, business_tenant_id),
            businessTenantId: business_tenant_id,
          }
          : {}),
        orders: [{ order_id, payment_status, token_no }],
      });
    } else {
      invoices[indexByKey.get(key)].orders.push({
        order_id,
        payment_status,
        token_no,
      });
    }
  }

  return invoices;
};

exports.getInvoices = async (req, res) => {
  try {
    const scope = req.dataScope;

    const from = req.query.from || null;
    const to = req.query.to || null;
    const type = req.query.type;

    if (!type) {
      return res.status(400).json({
        success: false,
        message: req.__("please_provide_required_details"), // Translate message
      });
    }

    if (type == "custom") {
      if (!(from && to)) {
        return res.status(400).json({
          success: false,
          message: req.__("provide_from_to_dates"), // Translate message
        });
      }
    }

    const result = await getInvoicesDB(type, from, to, scope);

    if (result.length > 0) {
      return res.status(200).json(groupInvoiceRows(result, scope));
    } else {
      return res.status(200).json([]);
    }
  } catch (error) {
    console.error(error);
    return res.status(500).json({
      success: false,
      message: req.__("something_went_wrong_try_later"), // Translate message
    });
  }
};

exports.searchInvoices = async (req, res) => {
  try {
    const scope = req.dataScope;
    const searchString = req.query.q;

    if (!searchString) {
      return res.status(400).json({
        success: false,
        message: req.__("please_provide_required_details"), // Translate message
      });
    }

    const result = await searchInvoicesDB(searchString, scope);

    if (result.length > 0) {
      return res.status(200).json(groupInvoiceRows(result, scope));
    } else {
      return res.status(200).json([]);
    }
  } catch (error) {
    console.error(error);
    return res.status(500).json({
      success: false,
      message: req.__("something_went_wrong_try_later"), // Translate message
    });
  }
};

const INVOICE_ACTION_ERROR_MESSAGES = {
  INVOICE_NOT_FOUND: "invoice_not_found",
  INVOICE_ALREADY_VOIDED: "invoice_already_voided",
};

exports.voidInvoice = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const username = req.user.username;
    const invoiceId = req.params.id;
    const reason = req.body?.reason?.trim();

    if (!reason) {
      return res.status(400).json({
        success: false,
        message: req.__("please_provide_required_details"), // Translate message
      });
    }

    // Void needs no manager today, but the audit trail records one when present:
    // a register manager voiding counts as self-approved, and a cashier may
    // attach a manager's Quick PIN.
    const isManager = await hasScope(req, SCOPES.REGISTER_MANAGE);
    let approvedBy = isManager ? username : null;
    if (!isManager && req.body?.managerPin) {
      const approval = await resolveManagerApproval(req, SCOPES.REGISTER_MANAGE);
      if (!approval.approved) {
        return res.status(403).json({ success: false, code: approval.reason, message: "Invalid manager PIN." });
      }
      approvedBy = approval.approvedBy;
    }

    const result = await voidInvoiceDB(invoiceId, tenantId, reason, username, {
      session: req.registerSession,
      allowClosedSession: isManager,
      approvedBy,
    });

    const io = req.app.get("io");
    if (io) io.to(String(tenantId)).emit("register_update", { action: "invoice_voided", invoiceId: Number(invoiceId) });

    // A voided bill must come off the guest's hotel folio too.
    getOrderIdsForInvoiceDB(invoiceId, tenantId)
      .then(async (orderIds) => {
        const { voidRoomChargeForOrderDB } = require("../services/pms.service");
        for (const oid of orderIds || []) {
          await voidRoomChargeForOrderDB(tenantId, oid, `Invoice #${invoiceId} voided: ${reason}`);
        }
      })
      .catch((err) => console.error("[PMS] void room charge on invoice void failed:", err.message));

    // Fire-and-forget: never let a notification failure affect the void's
    // response, and never delay the response waiting on it (same contract as
    // notifyOrderReady/notifyCaptainCall).
    getOrderIdsForInvoiceDB(invoiceId, tenantId)
      .then((orderIds) =>
        notifyVoidInvoice(tenantId, {
          invoiceId,
          voidedByName: req.user.name || username,
          voidReason: reason,
          voidedAt: new Date().toISOString(),
          orderIds,
        })
      )
      .catch((err) => console.error("[push] void invoice notify failed:", err));

    return res.status(200).json({ success: true, invoice: result });
  } catch (error) {
    if (error?.code === "INVOICE_SESSION_CLOSED") {
      return res.status(403).json({
        success: false,
        code: error.code,
        message: "This invoice's register has already been closed (Z-report printed). Only a register manager can void it.",
      });
    }
    if (INVOICE_ACTION_ERROR_MESSAGES[error?.code]) {
      return res.status(400).json({
        success: false,
        message: req.__(INVOICE_ACTION_ERROR_MESSAGES[error.code]), // Translate message
      });
    }
    console.error(error);
    return res.status(500).json({
      success: false,
      message: req.__("something_went_wrong_try_later"), // Translate message
    });
  }
};

exports.getRefundableItems = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const [data, refunds] = await Promise.all([
      getRefundableItemsDB(tenantId, req.params.id),
      getInvoiceRefundsDB(tenantId, req.params.id),
    ]);
    return res.status(200).json({ ...data, refunds, reasonCodes: REFUND_REASON_CODES });
  } catch (error) {
    return sendRegisterError(req, res, error, "getRefundableItems");
  }
};

exports.refundInvoice = async (req, res) => {
  try {
    const tenantId = req.user.tenant_id;
    const { refundType, amount, items, reasonCode, reason, paymentTypeId } = req.body || {};

    if (!REFUND_REASON_CODES.includes(reasonCode)) {
      return res.status(400).json({ success: false, message: "Choose a refund reason." });
    }
    if (reasonCode === "OTHER" && !String(reason || "").trim()) {
      return res.status(400).json({ success: false, message: "Describe the reason for the refund." });
    }

    // Cash leaves a drawer, so a cash refund needs an open till when sessions are enforced.
    const settings = req.registerSettings;
    if (!req.registerSession && Number(settings?.enforce_session) === 1) {
      return res.status(409).json({ success: false, code: "REGISTER_CLOSED", message: "Open a register before refunding." });
    }

    // Large refunds need a manager on top of the refund permission. The amount is
    // estimated here for the check; the service computes the exact figure.
    let approvedBy = null;
    const threshold = Number(settings?.refund_pin_threshold || 0);
    if (threshold > 0) {
      const preview = await getRefundableItemsDB(tenantId, req.params.id);
      let estimate = Number(amount) || 0;
      if (refundType === "FULL") estimate = preview.invoice.refundable;
      if (refundType === "ITEMS") {
        const gross = preview.items.reduce((acc, it) => acc + it.price * it.quantity, 0) || 1;
        estimate = (items || []).reduce((acc, req) => {
          const line = preview.items.find((it) => Number(it.orderItemId) === Number(req.orderItemId));
          return acc + (line ? (line.price * (Number(req.quantity) || 0) / gross) * preview.invoice.total : 0);
        }, 0);
      }
      if (estimate > threshold) {
        const approval = await resolveManagerApproval(req, SCOPES.REGISTER_MANAGE);
        if (!approval.approved) {
          return res.status(403).json({
            success: false,
            code: approval.reason,
            message: approval.reason === "INVALID_MANAGER_PIN" ? "Invalid manager PIN." : "Refunds over this amount need manager approval.",
          });
        }
        approvedBy = approval.approvedBy;
      }
    }

    const refund = await refundInvoiceDB(tenantId, req.params.id, {
      session: req.registerSession,
      refundType,
      amount,
      items,
      reasonCode,
      reason: String(reason || "").trim() || null,
      paymentTypeId: paymentTypeId || null,
      username: req.user.username,
      approvedBy,
    });

    const io = req.app.get("io");
    if (io) io.to(String(tenantId)).emit("register_update", { action: "invoice_refunded", invoiceId: Number(req.params.id) });

    return res.status(200).json({ success: true, message: `Refund #${refund.refundNo} recorded.`, refund });
  } catch (error) {
    return sendRegisterError(req, res, error, "refundInvoice");
  }
};

exports.getInvoiceOrders = async (req, res) => {
  try {
    const scope = req.dataScope;
    const orderIds = req.body.orderIds;
    const invoiceId = req.body.invoiceId;

    if (!orderIds || orderIds?.length == 0) {
      return res.status(400).json({
        success: false,
        message: req.__("invalid_request"), // Translate message
      });
    }

    // Orders are resolved FIRST and scoped to the caller's businesses. Order ids
    // are globally unique, so this is unambiguous; invoice numbers are not
    // (they restart per business), which is why the invoice is then looked up
    // against the business that actually owns these orders rather than against
    // the whole group.
    const invoiceOrdersData = await getInvoiceOrdersDB(orderIds, scope);
    const { kitchenOrders, kitchenOrdersItems, addons } = invoiceOrdersData;

    if (kitchenOrders.length === 0) {
      return res.status(404).json({
        success: false,
        message: req.__("no_records_found"),
      });
    }


    const owningTenantId = kitchenOrders[0].business_tenant_id;
    const invoiceData = await getInvoiceByIdDB(invoiceId, {
      mode: "tenant",
      tenantIds: [owningTenantId],
    });

    if (!invoiceData) {
      return res.status(404).json({
        success: false,
        message: req.__("no_records_found"),
      });
    }
    const { sub_total, tax_total, discount_total, discount_type, discount_value, service_charge_total, applied_promotions, promotion_discount_total, total, status, voided_at, voided_by, void_reason } = invoiceData;

    const formattedOrders = kitchenOrders.map(({ business_tenant_id, ...order }) => {
      // business_tenant_id is fetched for the ownership lookup above but is an
      // internal field — dropped here so a single-business response carries
      // exactly the keys it did before Enterprise mode.
      const orderItems = kitchenOrdersItems.filter(
        (oi) => oi.order_id == order.id
      );

      orderItems.forEach((oi, index) => {
        let addonsIds = [];
        try {
          addonsIds = oi?.addons ? JSON.parse(oi?.addons) : [];
        } catch (e) {
          addonsIds = [];
        }

        if (Array.isArray(addonsIds) && addonsIds.length > 0) {
          const itemAddons = addonsIds.map((addonRef) => {
            if (typeof addonRef === 'object' && addonRef !== null) {
              return addonRef;
            }
            const found = addons.find((a) =>
              (typeof addonRef === 'number' || !isNaN(Number(addonRef)))
                ? a.id == addonRef
                : a.title?.toLowerCase() === String(addonRef).toLowerCase()
            );
            return found || { id: null, title: String(addonRef), price: 0 };
          });
          orderItems[index].addons = [...itemAddons.filter(Boolean)];
        } else {
          orderItems[index].addons = [];
        }
      });

      return {
        ...order,
        items: orderItems,
      };
    });

    return res.status(200).json({
      subtotal: sub_total,
      taxTotal: tax_total,
      serviceChargeTotal: service_charge_total,
      discountType: discount_type,
      discountValue: discount_value,
      discountTotal: discount_total,
      applied_promotions: applied_promotions,
      promotion_discount_total: promotion_discount_total,
      total: total,
      // Identifies the owning business on the detail view. Only added when
      // consolidating, so the single-business response is unchanged.
      ...(scope?.mode === "all"
        ? { business: businessNameOf(scope, owningTenantId), businessTenantId: owningTenantId }
        : {}),
      status: status,
      voidedAt: voided_at,
      voidedBy: voided_by,
      voidReason: void_reason,
      orders: formattedOrders,
    });
  } catch (error) {
    console.error(error);
    return res.status(500).json({
      success: false,
      message: req.__("something_went_wrong_try_later"), // Translate message
    });
  }
};

/** Log a receipt reprint on the invoice's activity trail. Printing itself happens on the client. */
exports.recordInvoiceReprint = async (req, res) => {
  try {
    const invoiceId = Number(req.params.id);
    if (!Number.isInteger(invoiceId) || invoiceId <= 0) {
      return res.status(400).json({ success: false, message: req.__("please_provide_required_details") });
    }
    const reprintNo = await recordInvoiceReprintDB(req.user.tenant_id, invoiceId, {
      username: req.user.username,
      session: req.registerSession,
      source: req.body?.source,
    });
    if (reprintNo == null) {
      return res.status(404).json({ success: false, message: req.__("invoice_not_found") });
    }
    return res.status(200).json({ success: true, reprintNo });
  } catch (error) {
    console.error(error);
    return res.status(500).json({ success: false, message: req.__("something_went_wrong_try_later") });
  }
};

exports.getInvoicePublicLink = async (req, res) => {
  try {
    const invoiceId = Number(req.params.id);
    const tenantId = req.user.tenant_id;

    if (!Number.isInteger(invoiceId) || invoiceId <= 0) {
      return res.status(400).json({ success: false, message: "Invalid invoice ID" });
    }

    const token = await getOrCreateInvoicePublicTokenDB(invoiceId, tenantId);
    if (!token) {
      return res.status(404).json({ success: false, message: "Invoice not found" });
    }

    return res.status(200).json({
      success: true,
      token,
      path: `/r/${token}`,
    });
  } catch (error) {
    console.error("[getInvoicePublicLink] Error:", error);
    return res.status(500).json({
      success: false,
      message: req.__("something_went_wrong_try_later"),
    });
  }
};
