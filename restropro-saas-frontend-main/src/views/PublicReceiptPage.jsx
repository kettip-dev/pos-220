import React, { useEffect, useState } from "react";
import { useParams } from "react-router-dom";
import axios from "axios";
import { API } from "../config/config";
import { getImageURL } from "../helpers/ImageHelper";
import {
  IconPrinter,
  IconCheck,
  IconAlertCircle,
  IconReceipt,
  IconLoader2,
  IconClock,
  IconBan,
} from "@tabler/icons-react";

export default function PublicReceiptPage() {
  const { token } = useParams();
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [receipt, setReceipt] = useState(null);

  useEffect(() => {
    let active = true;
    async function load() {
      try {
        setLoading(true);
        setError("");
        const res = await axios.get(`${API}/public/receipt/${token}`);
        if (!active) return;
        if (res.data?.success) {
          setReceipt(res.data);
        } else {
          setError(res.data?.message || "Receipt not found");
        }
      } catch (err) {
        if (!active) return;
        setError(
          err?.response?.data?.message ||
            "This receipt link is invalid or unavailable."
        );
      } finally {
        if (active) setLoading(false);
      }
    }
    if (token) load();
    return () => {
      active = false;
    };
  }, [token]);

  if (loading) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="flex flex-col items-center gap-3 text-slate-500">
          <IconLoader2 size={32} className="animate-spin text-emerald-600" />
          <p className="text-sm font-medium">Loading receipt...</p>
        </div>
      </div>
    );
  }

  if (error || !receipt) {
    return (
      <div className="min-h-screen bg-slate-100 flex items-center justify-center p-6">
        <div className="w-full max-w-sm bg-white rounded-3xl shadow-xl border border-slate-200 p-8 text-center space-y-3">
          <div className="w-14 h-14 mx-auto rounded-2xl bg-rose-50 text-rose-500 flex items-center justify-center">
            <IconAlertCircle size={30} />
          </div>
          <h1 className="text-lg font-bold text-slate-900">Receipt Unavailable</h1>
          <p className="text-sm text-slate-500">{error || "Receipt not found."}</p>
        </div>
      </div>
    );
  }

  const { invoice, store, printSettings, items } = receipt;
  const currency = store?.currency || "$";
  const rate = Number(store?.exchangeRateUsdToKhr || 4100);
  const storeLogo = store?.storeImage ? getImageURL(store.storeImage) : null;
  const fmt = (n) => `${currency}${Number(n || 0).toFixed(2)}`;
  const fmtKhr = (usd) => `${Math.round((Number(usd || 0) * rate) / 100) * 100} ៛`;

  const isVoid = String(invoice.status).toUpperCase() === "VOID";
  const isUnpaid = String(invoice.paymentStatus).toLowerCase() === "unpaid";

  const dateStr = invoice.createdAt
    ? new Date(invoice.createdAt).toLocaleString("en-GB", {
        day: "2-digit",
        month: "short",
        year: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      })
    : "";

  return (
    <div className="min-h-screen bg-slate-100 py-6 px-4 print:bg-white print:p-0">
      <div className="w-full max-w-md mx-auto space-y-4">
        {/* Print Action Bar (hidden when printing) */}
        <div className="flex items-center justify-between print:hidden">
          <div className="flex items-center gap-2 text-slate-600 text-xs font-bold">
            <IconReceipt size={16} className="text-emerald-600" />
            <span>Digital Receipt</span>
          </div>
          <button
            type="button"
            onClick={() => window.print()}
            className="min-h-[42px] px-4 rounded-xl bg-emerald-600 hover:bg-emerald-700 text-white text-xs font-bold flex items-center gap-1.5 shadow-sm transition active:scale-95 cursor-pointer"
          >
            <IconPrinter size={16} />
            <span>Print / Save PDF</span>
          </button>
        </div>

        {/* Digital Receipt Card */}
        <div className="bg-white rounded-3xl shadow-xl border border-slate-200 overflow-hidden print:shadow-none print:border-0 print:rounded-none">
          {/* Header */}
          <div className="px-6 pt-7 pb-5 text-center border-b border-dashed border-slate-200 space-y-2">
            {printSettings?.showStoreDetails !== false && (
              <>
                {storeLogo ? (
                  <img
                    src={storeLogo}
                    alt={store?.storeName}
                    className="w-16 h-16 mx-auto rounded-2xl object-cover border border-slate-200 shadow-xs"
                  />
                ) : (
                  <div className="w-14 h-14 mx-auto rounded-2xl bg-emerald-50 text-emerald-600 flex items-center justify-center">
                    <IconReceipt size={28} />
                  </div>
                )}
                <h1 className="text-xl font-black text-slate-900 leading-tight">
                  {store?.storeName || "POS AllKh"}
                </h1>
                {store?.address && (
                  <p className="text-xs text-slate-500">{store.address}</p>
                )}
                {store?.phone && (
                  <p className="text-xs text-slate-500">Tel: {store.phone}</p>
                )}
              </>
            )}

            {printSettings?.header && (
              <p className="text-xs text-slate-600 whitespace-pre-wrap pt-1">
                {printSettings.header}
              </p>
            )}

            <div className="pt-2 flex justify-center">
              {isVoid ? (
                <span className="inline-flex items-center gap-1 px-3 py-1 rounded-full bg-rose-100 text-rose-700 text-xs font-extrabold">
                  <IconBan size={13} /> VOIDED
                </span>
              ) : isUnpaid ? (
                <span className="inline-flex items-center gap-1 px-3 py-1 rounded-full bg-amber-100 text-amber-800 text-xs font-extrabold">
                  <IconClock size={13} /> UNPAID
                </span>
              ) : (
                <span className="inline-flex items-center gap-1 px-3 py-1 rounded-full bg-emerald-100 text-emerald-700 text-xs font-extrabold">
                  <IconCheck size={13} stroke={3} /> PAID
                </span>
              )}
            </div>
          </div>

          {/* Meta Details */}
          <div className="px-6 py-4 bg-slate-50/70 border-b border-dashed border-slate-200 grid grid-cols-2 gap-y-2 text-xs">
            <div>
              <span className="text-slate-400 block">Invoice #</span>
              <span className="font-bold text-slate-800 font-mono">#{invoice.id}</span>
            </div>
            <div className="text-right">
              <span className="text-slate-400 block">Date</span>
              <span className="font-semibold text-slate-800">{dateStr}</span>
            </div>
            <div>
              <span className="text-slate-400 block">Customer</span>
              <span className="font-semibold text-slate-800">{invoice.customerName}</span>
            </div>
            <div className="text-right">
              <span className="text-slate-400 block">Type</span>
              <span className="font-semibold text-slate-800 capitalize">
                {invoice.deliveryType}
                {invoice.tableTitle ? ` • ${invoice.tableTitle}` : ""}
              </span>
            </div>
            {invoice.tokens && (
              <div>
                <span className="text-slate-400 block">Token</span>
                <span className="font-semibold text-slate-800 font-mono">
                  #{invoice.tokens}
                </span>
              </div>
            )}
            <div className={invoice.tokens ? "text-right" : "col-span-2"}>
              <span className="text-slate-400 block">Payment</span>
              <span className="font-semibold text-slate-800">{invoice.paymentType}</span>
            </div>
          </div>

          {/* Items */}
          <div className="px-6 py-4 space-y-3 border-b border-dashed border-slate-200">
            <div className="flex items-center justify-between text-[11px] font-bold uppercase tracking-wider text-slate-400">
              <span>Items</span>
              <span>{invoice.totalItemsCount} total</span>
            </div>
            {items.map((item) => (
              <div key={item.id} className="flex items-start justify-between gap-3">
                <div className="min-w-0">
                  <p className="text-sm font-bold text-slate-900">
                    {item.quantity}x {item.title}
                  </p>
                  {item.variantTitle && (
                    <p className="text-xs text-slate-500">{item.variantTitle}</p>
                  )}
                  {item.addons?.length > 0 && (
                    <p className="text-xs text-slate-500">
                      + {item.addons.map((a) => a.title).join(", ")}
                    </p>
                  )}
                  {item.notes && (
                    <p className="text-xs italic text-slate-400">* {item.notes}</p>
                  )}
                </div>
                <span className="text-sm font-bold text-slate-800 font-mono shrink-0">
                  {fmt(item.quantity * item.price)}
                </span>
              </div>
            ))}
          </div>

          {/* Totals */}
          <div className="px-6 py-4 space-y-2 text-sm">
            <div className="flex justify-between text-slate-600">
              <span>Total Items</span>
              <span className="font-mono font-semibold">{invoice.totalItemsCount}</span>
            </div>
            <div className="flex justify-between text-slate-600">
              <span>Subtotal</span>
              <span className="font-mono">{fmt(invoice.subTotal)}</span>
            </div>
            {invoice.discountTotal > 0 && (
              <div className="flex justify-between text-emerald-700">
                <span>Discount</span>
                <span className="font-mono">-{fmt(invoice.discountTotal)}</span>
              </div>
            )}
            {invoice.promotionDiscountTotal > 0 && (
              <div className="flex justify-between text-emerald-700">
                <span>Promotions</span>
                <span className="font-mono">-{fmt(invoice.promotionDiscountTotal)}</span>
              </div>
            )}
            {invoice.customerGroupDiscountTotal > 0 && (
              <div className="flex justify-between text-emerald-700">
                <span>{invoice.customerGroupName || "Group"} Discount</span>
                <span className="font-mono">-{fmt(invoice.customerGroupDiscountTotal)}</span>
              </div>
            )}
            {invoice.serviceChargeTotal > 0 && (
              <div className="flex justify-between text-slate-600">
                <span>Service Charge</span>
                <span className="font-mono">{fmt(invoice.serviceChargeTotal)}</span>
              </div>
            )}
            {invoice.taxTotal > 0 && (
              <div className="flex justify-between text-slate-600">
                <span>Tax</span>
                <span className="font-mono">{fmt(invoice.taxTotal)}</span>
              </div>
            )}
            {invoice.tipAmount > 0 && (
              <div className="flex justify-between text-slate-600">
                <span>Tip</span>
                <span className="font-mono">{fmt(invoice.tipAmount)}</span>
              </div>
            )}

            <div className="pt-3 mt-1 border-t border-slate-200 flex items-baseline justify-between">
              <span className="text-base font-black text-slate-900">Total</span>
              <div className="text-right">
                <p className="text-2xl font-black text-emerald-600 font-mono leading-tight">
                  {fmt(invoice.total)}
                </p>
                {currency === "$" && (
                  <p className="text-xs font-semibold text-slate-400 font-mono">
                    ≈ {fmtKhr(invoice.total)}
                  </p>
                )}
              </div>
            </div>

            {invoice.refundedTotal > 0 && (
              <div className="flex justify-between text-rose-600 text-xs font-bold pt-1">
                <span>Refunded</span>
                <span className="font-mono">-{fmt(invoice.refundedTotal)}</span>
              </div>
            )}
          </div>

          {/* Footer */}
          <div className="px-6 py-5 bg-slate-50 border-t border-dashed border-slate-200 text-center space-y-1">
            <p className="text-xs text-slate-600 whitespace-pre-wrap">
              {printSettings?.footer || "Thank you for your visit!"}
            </p>
            <p className="text-[10px] text-slate-400">Powered by POS AllKh</p>
          </div>
        </div>
      </div>
    </div>
  );
}
