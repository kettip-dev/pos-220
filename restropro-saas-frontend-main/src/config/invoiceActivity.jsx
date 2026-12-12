import {
  IconBan,
  IconCash,
  IconClockDollar,
  IconFileInvoice,
  IconGift,
  IconPercentage,
  IconPrinter,
  IconReceiptRefund,
  IconRestore,
  IconShoppingCart,
  IconTrash,
  IconWallet,
  IconWriting,
} from "@tabler/icons-react";

/**
 * How each invoice activity looks, shared by the invoice timeline modal and the
 * Invoice Audit Log page. `tone` picks the colour set below.
 * `afterPayment` marks actions that change or re-issue a bill once it is paid:
 * the ones an owner reviews for theft and mistakes.
 */
export const INVOICE_ACTIVITY = {
  ORDER_OPENED: { labelKey: "auditLogs.action_order_opened", label: "Order opened", tone: "slate", Icon: IconShoppingCart },
  ITEM_COMP: { labelKey: "auditLogs.action_item_comp", label: "Item comp", tone: "amber", Icon: IconGift },
  ITEM_DISCOUNT: { labelKey: "auditLogs.action_item_discount", label: "Item discount", tone: "amber", Icon: IconPercentage },
  ITEM_VOID: { labelKey: "auditLogs.action_item_void", label: "Item void", tone: "amber", Icon: IconTrash },
  ITEM_RESTORE: { labelKey: "auditLogs.action_item_restore", label: "Item restored", tone: "slate", Icon: IconRestore },
  CREATED: { labelKey: "auditLogs.action_created", label: "Created", tone: "blue", Icon: IconFileInvoice },
  PAYMENT: { labelKey: "auditLogs.action_payment", label: "Paid", tone: "green", Icon: IconCash },
  PAY_LATER: { labelKey: "auditLogs.action_pay_later", label: "Pay later", tone: "amber", Icon: IconClockDollar },
  DUE_PAYMENT: { labelKey: "auditLogs.action_due_payment", label: "Due payment", tone: "green", Icon: IconWallet },
  REPRINT: { labelKey: "auditLogs.action_reprint", label: "Reprint", tone: "violet", Icon: IconPrinter, afterPayment: true },
  REFUND: { labelKey: "auditLogs.action_refund", label: "Refund", tone: "orange", Icon: IconReceiptRefund, afterPayment: true },
  WRITE_OFF: { labelKey: "auditLogs.action_write_off", label: "Write-off", tone: "orange", Icon: IconWriting, afterPayment: true },
  VOID: { labelKey: "auditLogs.action_void", label: "Void", tone: "red", Icon: IconBan, afterPayment: true },
};

/** Actions stored in invoice_audit_log, i.e. the ones the audit page can filter on. */
export const AUDIT_LOG_ACTIONS = ["VOID", "REFUND", "REPRINT", "PAY_LATER", "DUE_PAYMENT", "WRITE_OFF"];

export const ACTIVITY_TONES = {
  slate: {
    dot: "bg-slate-100 text-slate-600 dark:bg-neutral-800 dark:text-slate-300",
    badge: "bg-slate-100 text-slate-700 border-slate-200 dark:bg-neutral-800 dark:text-slate-300 dark:border-neutral-700",
  },
  blue: {
    dot: "bg-blue-100 text-blue-600 dark:bg-blue-950/70 dark:text-blue-300",
    badge: "bg-blue-50 text-blue-700 border-blue-200 dark:bg-blue-950/70 dark:text-blue-300 dark:border-blue-800",
  },
  green: {
    dot: "bg-emerald-100 text-emerald-600 dark:bg-emerald-950/70 dark:text-emerald-300",
    badge: "bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950/70 dark:text-emerald-300 dark:border-emerald-800",
  },
  amber: {
    dot: "bg-amber-100 text-amber-700 dark:bg-amber-950/70 dark:text-amber-300",
    badge: "bg-amber-50 text-amber-800 border-amber-200 dark:bg-amber-950/70 dark:text-amber-300 dark:border-amber-800",
  },
  orange: {
    dot: "bg-orange-100 text-orange-600 dark:bg-orange-950/70 dark:text-orange-300",
    badge: "bg-orange-50 text-orange-700 border-orange-200 dark:bg-orange-950/70 dark:text-orange-300 dark:border-orange-800",
  },
  violet: {
    dot: "bg-violet-100 text-violet-600 dark:bg-violet-950/70 dark:text-violet-300",
    badge: "bg-violet-50 text-violet-700 border-violet-200 dark:bg-violet-950/70 dark:text-violet-300 dark:border-violet-800",
  },
  red: {
    dot: "bg-red-100 text-red-600 dark:bg-red-950/70 dark:text-red-300",
    badge: "bg-red-50 text-red-700 border-red-200 dark:bg-red-950/70 dark:text-red-300 dark:border-red-800",
  },
};

const FALLBACK = { label: null, tone: "slate", Icon: IconFileInvoice };

export const activityMeta = (type) => INVOICE_ACTIVITY[type] || { ...FALLBACK, label: String(type || "").replace(/_/g, " ").toLowerCase() };

/** Translated label for an action, falling back to English. */
export const activityLabel = (t, type) => {
  const meta = activityMeta(type);
  return meta.labelKey ? t(meta.labelKey, meta.label) : meta.label;
};
