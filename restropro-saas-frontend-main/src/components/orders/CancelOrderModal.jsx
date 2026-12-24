import React, { useEffect, useState } from "react";
import { useTranslation } from "react-i18next";
import clsx from "clsx";
import ManagerPinModal from "../common/ManagerPinModal";
import { LINE_REASONS, reasonLabel } from "../pos/POSLineAdjustDrawer";

/**
 * Cancel an order: a reason is always saved, and a manager PIN is asked for
 * when the server says the signed-in user cannot approve it.
 *
 * `onConfirm({ reasonCode, note, managerPin })` resolves to "pin" when a manager must approve.
 */
export default function CancelOrderModal({ orderIds, onClose, onConfirm }) {
  const { t } = useTranslation();
  const isOpen = orderIds?.length > 0;
  const [reason, setReason] = useState(null);
  const [note, setNote] = useState("");
  const [isBusy, setIsBusy] = useState(false);
  const [pinOpen, setPinOpen] = useState(false);

  useEffect(() => {
    if (!isOpen) return;
    setReason(null);
    setNote("");
    setPinOpen(false);
  }, [isOpen]);

  if (!isOpen) return null;

  const submit = async (managerPin) => {
    setIsBusy(true);
    const result = await onConfirm({ reasonCode: reason, note: note.trim() || undefined, managerPin });
    setIsBusy(false);
    setPinOpen(result === "pin");
  };
  const canSubmit = !isBusy && reason && (reason !== "OTHER" || note.trim());

  if (pinOpen) {
    return (
      <ManagerPinModal
        isOpen
        onClose={() => setPinOpen(false)}
        onSuccess={(pin) => submit(pin)}
        title={t("pos_ops.manager_approval", "Manager approval")}
        description={t("orders.cancel_needs_manager", "A manager PIN is required to cancel an order.")}
      />
    );
  }

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/50">
      <div className="w-full max-w-md border border-slate-200 dark:border-zinc-800 rounded-3xl bg-white dark:bg-zinc-900 p-6">
        <h3 className="font-black text-lg text-slate-900 dark:text-white">{t("orders.alert")}</h3>
        <p className="py-3 text-sm text-slate-600 dark:text-zinc-300">{t("orders.cancel_order_alert")}</p>
        <div className="flex flex-wrap gap-2">
          {LINE_REASONS.void.map((code) => (
            <button
              key={code}
              type="button"
              onClick={() => setReason(code)}
              className={clsx(
                "min-h-[42px] px-3 rounded-xl text-xs font-bold border transition active:scale-95 cursor-pointer",
                reason === code
                  ? "bg-rose-600 border-rose-600 text-white"
                  : "border-slate-200 dark:border-zinc-700 text-slate-700 dark:text-zinc-200"
              )}
            >
              {reasonLabel(t, code)}
            </button>
          ))}
        </div>
        <input
          value={note}
          onChange={(e) => setNote(e.target.value)}
          maxLength={200}
          placeholder={reason === "OTHER" ? t("orders.cancel_note_required", "Write the reason") : t("orders.cancel_note", "Note (optional)")}
          className="mt-3 w-full min-h-[42px] px-3 rounded-xl border border-slate-200 dark:border-zinc-700 bg-white dark:bg-zinc-800 text-sm text-slate-900 dark:text-white"
        />
        <div className="mt-5 flex justify-end gap-2">
          <button
            type="button"
            onClick={onClose}
            className="min-h-[42px] px-4 py-2 rounded-xl border border-slate-200 dark:border-zinc-700 bg-slate-100 dark:bg-zinc-800 text-slate-700 dark:text-zinc-200 text-xs font-bold transition active:scale-95 cursor-pointer"
          >
            {t("orders.dismiss")}
          </button>
          <button
            type="button"
            disabled={!canSubmit}
            onClick={() => submit()}
            className="min-h-[42px] px-4 py-2 rounded-xl bg-rose-600 hover:bg-rose-700 disabled:opacity-50 text-white text-xs font-bold transition active:scale-95 cursor-pointer"
          >
            {t("orders.confirm")}
          </button>
        </div>
      </div>
    </div>
  );
}
