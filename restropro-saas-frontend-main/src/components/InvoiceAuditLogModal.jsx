import React, { useEffect } from "react";
import { useTranslation } from "react-i18next";
import { IconX } from "@tabler/icons-react";
import clsx from "clsx";
import { iconStroke } from "../config/config";
import { ACTIVITY_TONES } from "../config/invoiceActivity";
import { InvoiceActivitySummary, InvoiceActivityTimeline, useInvoiceTimeline } from "./InvoiceActivity";

/**
 * Full activity history of one invoice in a modal: who opened the order, item
 * comps / voids, who created the bill, every payment line, then anything after
 * payment (reprints, refunds, voids, pay-later). Fetches only when opened.
 */
export default function InvoiceAuditLogModal({ isOpen, onClose, invoiceId, currency = "" }) {
  const { t } = useTranslation();
  const { timeline, isLoading, error } = useInvoiceTimeline(invoiceId, isOpen);

  useEffect(() => {
    const handleKeyDown = (e) => {
      if (e.key === "Escape" && isOpen) onClose();
    };
    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [isOpen, onClose]);

  if (!isOpen) return null;
  const invoice = timeline?.invoice;
  const money = (n) => `${currency}${Number(n || 0).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

  return (
    <div
      className="fixed inset-0 z-[9999] bg-black/40 backdrop-blur-sm flex items-center justify-center p-4 animate-in fade-in duration-200"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        className="bg-white dark:bg-[#18181b] border border-restro-border-green rounded-2xl max-w-2xl w-full p-6 shadow-2xl relative text-restro-text max-h-[85vh] overflow-y-auto"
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

        {invoice && (
          <div className="mt-1 mb-4 flex flex-wrap items-center gap-2">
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
          </div>
        )}

        {isLoading && <p className="text-sm text-gray-500 dark:text-gray-400 py-8 text-center">{t("auditLogs.please_wait")}</p>}
        {!isLoading && error && <p className="text-sm text-red-600 py-8 text-center">{error}</p>}

        {!isLoading && !error && timeline && (
          <div className="space-y-5">
            <InvoiceActivitySummary timeline={timeline} currency={currency} />
            <InvoiceActivityTimeline timeline={timeline} currency={currency} />
          </div>
        )}
      </div>
    </div>
  );
}
