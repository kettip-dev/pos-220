import React, { useEffect, useMemo, useState } from "react";
import { useTranslation } from "react-i18next";
import { IconAlertTriangle, IconUserCheck, IconX } from "@tabler/icons-react";
import clsx from "clsx";
import { iconStroke } from "../config/config";
import { getInvoiceTimeline } from "../controllers/invoiceAuditLog.controller";
import { ACTIVITY_TONES, activityLabel, activityMeta } from "../config/invoiceActivity";

const formatTime = (value) => {
  if (!value) return "";
  const d = new Date(value);
  return Number.isNaN(d.getTime())
    ? ""
    : new Intl.DateTimeFormat("en", { dateStyle: "medium", timeStyle: "short" }).format(d);
};

/**
 * Full activity history of one invoice: who opened the order, item comps /
 * voids, who created the bill, every payment line, then anything after
 * payment (reprints, refunds, voids, pay-later). Fetches only when opened.
 */
export default function InvoiceAuditLogModal({ isOpen, onClose, invoiceId, currency = "" }) {
  const { t } = useTranslation();
  const [timeline, setTimeline] = useState(null);
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState(null);

  useEffect(() => {
    if (!isOpen || !invoiceId) return;
    let cancelled = false;

    (async () => {
      setIsLoading(true);
      setError(null);
      setTimeline(null);
      try {
        const res = await getInvoiceTimeline(invoiceId);
        if (!cancelled && res.status === 200) setTimeline(res.data);
      } catch (err) {
        console.error(err);
        if (!cancelled) setError(err?.response?.data?.message || t("auditLogs.error_loading"));
      } finally {
        if (!cancelled) setIsLoading(false);
      }
    })();

    return () => {
      cancelled = true;
    };
  }, [isOpen, invoiceId]);

  useEffect(() => {
    const handleKeyDown = (e) => {
      if (e.key === "Escape" && isOpen) onClose();
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [isOpen, onClose]);

  const money = (n) =>
    `${currency}${Number(n || 0).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

  const summary = useMemo(() => {
    if (!timeline) return null;
    const events = timeline.events || [];
    const payments = events.filter((e) => e.type === "PAYMENT");
    const cashiers = [...new Set(payments.map((p) => p.byName || p.by).filter(Boolean))];
    const after = events.filter((e) => activityMeta(e.type).afterPayment);
    const counts = after.reduce((acc, e) => ({ ...acc, [e.type]: (acc[e.type] || 0) + 1 }), {});
    return { payments, cashiers, counts, afterCount: after.length };
  }, [timeline]);

  if (!isOpen) return null;

  const invoice = timeline?.invoice;
  const events = timeline?.events || [];

  return (
    <div
      className="fixed inset-0 z-[9999] bg-black/40 backdrop-blur-sm flex items-center justify-center p-4 animate-in fade-in duration-200"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        className="bg-white dark:bg-[#1f1f1f] border border-restro-border-green rounded-2xl max-w-xl w-full p-6 shadow-2xl relative text-restro-text max-h-[85vh] overflow-y-auto"
        onClick={(e) => e.stopPropagation()}
      >
        <button
          onClick={onClose}
          className="absolute top-3 right-3 w-[42px] h-[42px] flex items-center justify-center text-gray-400 hover:text-gray-600 dark:hover:text-gray-200 rounded-full hover:bg-gray-100 dark:hover:bg-gray-800 transition active:scale-95"
          type="button"
          aria-label={t("auditLogs.close", "Close")}
        >
          <IconX size={18} stroke={iconStroke} />
        </button>

        <h3 className="font-bold text-lg text-gray-900 dark:text-white pr-12">
          {t("auditLogs.timeline_title", "Invoice #{{invoiceId}} activity", { invoiceId })}
        </h3>

        {invoice && summary && (
          <div className="mt-3 mb-5 grid grid-cols-2 gap-2 text-sm">
            <div className="rounded-xl bg-restro-gray px-3 py-2">
              <div className="text-xs text-gray-500 dark:text-gray-400">{t("auditLogs.created_by", "Created by")}</div>
              <div className="font-semibold truncate">{invoice.createdByName || invoice.createdBy || t("auditLogs.unknown_user")}</div>
              <div className="text-xs text-gray-500 dark:text-gray-400">{formatTime(invoice.createdAt)}</div>
            </div>
            <div className="rounded-xl bg-restro-gray px-3 py-2">
              <div className="text-xs text-gray-500 dark:text-gray-400">{t("auditLogs.paid_by", "Payment taken by")}</div>
              <div className="font-semibold truncate">
                {summary.cashiers.length ? summary.cashiers.join(", ") : "—"}
              </div>
              <div className="text-xs text-gray-500 dark:text-gray-400 truncate">
                {summary.payments.map((p) => `${p.method || ""} ${money(p.amount)}`.trim()).join(" + ") || money(invoice.total)}
              </div>
            </div>
            <div className="col-span-2 flex flex-wrap items-center gap-2">
              <span
                className={clsx(
                  "inline-flex items-center px-2 py-0.5 rounded text-[11px] font-bold tracking-wider uppercase border",
                  invoice.status === "VOID" ? ACTIVITY_TONES.red.badge : ACTIVITY_TONES.green.badge
                )}
              >
                {invoice.status}
              </span>
              <span className="text-xs text-gray-500 dark:text-gray-400">
                {t("auditLogs.total", "Total")} {money(invoice.total)}
                {invoice.register ? ` · ${invoice.register}` : ""}
                {invoice.business ? ` · ${invoice.business}` : ""}
              </span>
              {summary.afterCount > 0 && (
                <span className="inline-flex items-center gap-1 text-xs font-medium text-orange-700 dark:text-orange-300">
                  <IconAlertTriangle size={14} stroke={iconStroke} />
                  {Object.entries(summary.counts)
                    .map(([type, n]) => `${n} ${activityLabel(t, type).toLowerCase()}`)
                    .join(", ")}{" "}
                  {t("auditLogs.after_payment", "after payment")}
                </span>
              )}
            </div>
          </div>
        )}

        {isLoading && (
          <p className="text-sm text-gray-500 dark:text-gray-400 py-8 text-center">{t("auditLogs.please_wait")}</p>
        )}

        {!isLoading && error && <p className="text-sm text-red-600 py-8 text-center">{error}</p>}

        {!isLoading && !error && timeline && events.length === 0 && (
          <p className="text-sm text-gray-500 dark:text-gray-400 py-8 text-center">{t("auditLogs.no_history_for_invoice")}</p>
        )}

        {!isLoading && !error && events.length > 0 && (
          <ol className="relative border-s border-restro-border-green ms-3">
            {events.map((ev) => {
              const meta = activityMeta(ev.type);
              const tone = ACTIVITY_TONES[meta.tone] || ACTIVITY_TONES.slate;
              const Icon = meta.Icon;
              const who = ev.byName || ev.by || t("auditLogs.unknown_user");
              const showApprover = ev.approvedBy && ev.approvedBy !== ev.by;
              return (
                <li key={ev.id} className="mb-5 ms-6 last:mb-0">
                  <span
                    className={clsx(
                      "absolute flex items-center justify-center w-7 h-7 rounded-full -start-3.5 ring-4 ring-white dark:ring-[#1f1f1f]",
                      tone.dot
                    )}
                  >
                    <Icon size={14} stroke={iconStroke} />
                  </span>

                  <div className="flex items-center gap-2 mb-0.5 flex-wrap">
                    <span className={clsx("inline-flex items-center px-1.5 py-0.5 rounded text-[10px] font-bold tracking-wider uppercase border", tone.badge)}>
                      {activityLabel(t, ev.type)}
                    </span>
                    {ev.amount != null && <span className="text-sm font-semibold">{money(ev.amount)}</span>}
                    <time className="text-xs text-gray-500 dark:text-gray-400 ms-auto">{formatTime(ev.at)}</time>
                  </div>

                  {ev.title && <p className="text-sm font-medium text-restro-text">{ev.title}</p>}

                  <p className="text-sm text-gray-600 dark:text-gray-300">
                    {t("auditLogs.by", "By")} <span className="font-medium text-restro-text">{who}</span>
                    {ev.register ? <span className="text-gray-500 dark:text-gray-400"> · {ev.register}</span> : null}
                  </p>

                  {showApprover && (
                    <p className="text-xs text-emerald-700 dark:text-emerald-300 flex items-center gap-1 mt-0.5">
                      <IconUserCheck size={13} stroke={iconStroke} />
                      {t("auditLogs.approved_by", "Approved by")} {ev.approvedBy}
                    </p>
                  )}

                  {ev.statusChange && (
                    <p className="text-xs text-gray-500 dark:text-gray-400 mt-0.5">
                      {ev.statusChange.from} &rarr; {ev.statusChange.to}
                    </p>
                  )}

                  {ev.description && (
                    <p className="text-sm text-gray-600 dark:text-gray-300 mt-0.5 break-words">{ev.description}</p>
                  )}
                </li>
              );
            })}
          </ol>
        )}
      </div>
    </div>
  );
}
