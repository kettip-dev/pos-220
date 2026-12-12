import React, { useEffect, useMemo, useState } from "react";
import { useTranslation } from "react-i18next";
import { IconAlertTriangle, IconUserCheck } from "@tabler/icons-react";
import clsx from "clsx";
import { iconStroke } from "../config/config";
import { getInvoiceTimeline } from "../controllers/invoiceAuditLog.controller";
import { ACTIVITY_TONES, activityLabel, activityMeta } from "../config/invoiceActivity";

export const formatActivityTime = (value) => {
  if (!value) return "";
  const d = new Date(value);
  return Number.isNaN(d.getTime())
    ? ""
    : new Intl.DateTimeFormat("en", { dateStyle: "medium", timeStyle: "short" }).format(d);
};

const moneyFormatter = (currency) => (n) =>
  `${currency}${Number(n || 0).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

/** Load one invoice's activity timeline. `enabled` false skips the request (no permission, closed drawer). */
export function useInvoiceTimeline(invoiceId, enabled = true) {
  const { t } = useTranslation();
  const [timeline, setTimeline] = useState(null);
  const [isLoading, setIsLoading] = useState(false);
  const [error, setError] = useState(null);

  useEffect(() => {
    if (!enabled || !invoiceId) {
      setTimeline(null);
      setError(null);
      return;
    }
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
  }, [invoiceId, enabled]);

  return { timeline, isLoading, error };
}

const SETUP_TYPES = new Set(["ORDER_OPENED", "CREATED", "PAYMENT"]);

/** Who created it, who took payment, the last change and what happened after payment. */
export function summarizeTimeline(timeline) {
  if (!timeline) return null;
  const events = timeline.events || [];
  const payments = events.filter((e) => e.type === "PAYMENT");
  const cashiers = [...new Set(payments.map((p) => p.byName || p.by).filter(Boolean))];
  const changes = events.filter((e) => !SETUP_TYPES.has(e.type) && !String(e.type).startsWith("ITEM_"));
  const after = events.filter((e) => activityMeta(e.type).afterPayment);
  const counts = after.reduce((acc, e) => ({ ...acc, [e.type]: (acc[e.type] || 0) + 1 }), {});
  return {
    payments,
    cashiers,
    lastChange: changes.length ? changes[changes.length - 1] : null,
    counts,
    afterCount: after.length,
  };
}

function PersonCard({ label, name, sub, tone }) {
  return (
    <div className="rounded-xl border border-slate-200 dark:border-zinc-800 bg-white dark:bg-zinc-900/50 px-3 py-2 min-w-0">
      <div className="text-[11px] font-medium uppercase tracking-wide text-slate-500 dark:text-zinc-400">{label}</div>
      <div className={clsx("text-sm font-semibold truncate", tone || "text-slate-900 dark:text-white")}>{name}</div>
      {sub && <div className="text-xs text-slate-500 dark:text-zinc-400 truncate">{sub}</div>}
    </div>
  );
}

/** "Created by / Paid by / Last change" cards plus an after-payment warning line. */
export function InvoiceActivitySummary({ timeline, currency = "", onViewAll }) {
  const { t } = useTranslation();
  const summary = useMemo(() => summarizeTimeline(timeline), [timeline]);
  if (!timeline || !summary) return null;
  const money = moneyFormatter(currency);
  const invoice = timeline.invoice || {};
  const unknown = t("auditLogs.unknown_user", "Unknown");
  const last = summary.lastChange;

  return (
    <div className="space-y-2">
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-2">
        <PersonCard
          label={t("auditLogs.created_by", "Created by")}
          name={invoice.createdByName || invoice.createdBy || unknown}
          sub={formatActivityTime(invoice.createdAt)}
        />
        <PersonCard
          label={t("auditLogs.paid_by", "Payment taken by")}
          name={summary.cashiers.length ? summary.cashiers.join(", ") : "—"}
          sub={summary.payments.map((p) => `${p.method || ""} ${money(p.amount)}`.trim()).join(" + ") || null}
        />
        <PersonCard
          label={t("auditLogs.last_updated_by", "Last updated by")}
          name={last ? last.byName || last.by || unknown : t("auditLogs.no_changes", "No changes")}
          sub={last ? `${activityLabel(t, last.type)} · ${formatActivityTime(last.at)}` : null}
          tone={last && activityMeta(last.type).afterPayment ? "text-orange-700 dark:text-orange-300" : undefined}
        />
      </div>
      {(summary.afterCount > 0 || onViewAll) && (
        <div className="flex items-center gap-2 flex-wrap">
          {summary.afterCount > 0 && (
            <span className="inline-flex items-center gap-1 text-xs font-medium text-orange-700 dark:text-orange-300">
              <IconAlertTriangle size={14} stroke={iconStroke} />
              {Object.entries(summary.counts)
                .map(([type, n]) => `${n} ${activityLabel(t, type).toLowerCase()}`)
                .join(", ")}{" "}
              {t("auditLogs.after_payment", "after payment")}
            </span>
          )}
          {onViewAll && (
            <button
              type="button"
              onClick={onViewAll}
              className="ms-auto min-h-[42px] px-3 rounded-xl text-xs font-semibold text-emerald-700 dark:text-emerald-400 hover:bg-emerald-50 dark:hover:bg-emerald-950/40 transition active:scale-95"
            >
              {t("auditLogs.view_full_activity", "View full activity")} →
            </button>
          )}
        </div>
      )}
    </div>
  );
}

/** Vertical timeline of every event, oldest first. */
export function InvoiceActivityTimeline({ timeline, currency = "" }) {
  const { t } = useTranslation();
  const money = moneyFormatter(currency);
  const events = timeline?.events || [];

  if (!timeline) return null;
  if (events.length === 0) {
    return (
      <p className="text-sm text-gray-500 dark:text-gray-400 py-8 text-center">{t("auditLogs.no_history_for_invoice")}</p>
    );
  }

  return (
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
                "absolute flex items-center justify-center w-7 h-7 rounded-full -start-3.5 ring-4 ring-white dark:ring-[#18181b]",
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
              <time className="text-xs text-gray-500 dark:text-gray-400 ms-auto">{formatActivityTime(ev.at)}</time>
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

            {ev.description && <p className="text-sm text-gray-600 dark:text-gray-300 mt-0.5 break-words">{ev.description}</p>}
          </li>
        );
      })}
    </ol>
  );
}
