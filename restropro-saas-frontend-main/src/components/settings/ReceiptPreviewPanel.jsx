import React, { useState } from "react";
import { useTranslation } from "react-i18next";
import {
  IconReceipt,
  IconFileInvoice,
  IconToolsKitchen2,
  IconQrcode,
  IconReportMoney,
} from "@tabler/icons-react";
import { getImageURL } from "../../helpers/ImageHelper";

const SAMPLE_ITEMS = [
  {
    title: "Iced Caramel Macchiato",
    variant: "Tall (12 fl oz)",
    addons: ["Extra Espresso Shot", "Oat Milk"],
    notes: "Less sweet",
    qty: 2,
    price: 5.8,
  },
  {
    title: "Signature Croissant",
    variant: null,
    addons: [],
    notes: "Warm up",
    qty: 1,
    price: 3.25,
  },
];

const TOTAL_SAMPLE_QTY = SAMPLE_ITEMS.reduce((sum, i) => sum + i.qty, 0);
const SAMPLE_SUBTOTAL = SAMPLE_ITEMS.reduce((sum, i) => sum + i.qty * i.price, 0);
const SAMPLE_DISCOUNT = 1.0;
const SAMPLE_TAX = 1.39;
const SAMPLE_TOTAL = SAMPLE_SUBTOTAL - SAMPLE_DISCOUNT + SAMPLE_TAX;

const TABS = [
  { id: "receipt", label: "Receipt", icon: IconReceipt },
  { id: "bill", label: "Bill", icon: IconFileInvoice },
  { id: "kot", label: "KOT", icon: IconToolsKitchen2 },
  { id: "qr", label: "QR Slip", icon: IconQrcode },
  { id: "register", label: "Shift Report", icon: IconReportMoney },
];

export default function ReceiptPreviewPanel({
  storeSettings = {},
  pageFormat = "80",
  showStoreDetails = true,
  showCustomerDetails = true,
  showNotes = true,
  header = "",
  footer = "",
}) {
  const { t } = useTranslation();
  const [activeTab, setActiveTab] = useState("receipt");

  const is58mm = String(pageFormat) === "57" || String(pageFormat) === "58";
  const currency = storeSettings?.currency || "$";
  const rate = Number(storeSettings?.exchangeRateUsdToKhr || storeSettings?.exchange_rate_usd_to_khr || 4100);
  const storeName = storeSettings?.storeName || "Bong Coffee";
  const storeAddress = storeSettings?.address || "St. 271, Phnom Penh, Cambodia";
  const storePhone = storeSettings?.phone || "+855 12 345 678";
  const storeLogo = storeSettings?.storeImage ? getImageURL(storeSettings.storeImage) : null;
  const nowStr = "21 Dec 2026, 09:42 AM";

  const fmt = (n) => `${currency}${Number(n || 0).toFixed(2)}`;
  const fmtKhr = (usd) => `${Math.round((Number(usd || 0) * rate) / 100) * 100} ៛`;

  return (
    <div className="bg-slate-100/90 dark:bg-zinc-900/60 border border-slate-200 dark:border-zinc-800 rounded-2xl p-4 sm:p-5 flex flex-col gap-4">
      {/* Header + Paper width badge */}
      <div className="flex items-center justify-between gap-2">
        <div>
          <h4 className="text-sm font-bold text-slate-900 dark:text-white">
            {t("print_settings.live_preview", "Live Receipt Preview")}
          </h4>
          <p className="text-xs text-slate-500 dark:text-zinc-400">
            {t("print_settings.preview_hint", "Updates instantly as you change settings.")}
          </p>
        </div>
        <span className="text-[11px] font-bold px-2.5 py-1 rounded-full bg-white dark:bg-zinc-800 border border-slate-200 dark:border-zinc-700 text-slate-600 dark:text-zinc-300 shrink-0">
          {is58mm ? "58mm" : "80mm"}
        </span>
      </div>

      {/* Tab pills */}
      <div className="flex flex-wrap gap-1.5">
        {TABS.map(({ id, label, icon: Icon }) => {
          const isActive = activeTab === id;
          return (
            <button
              key={id}
              type="button"
              onClick={() => setActiveTab(id)}
              className={`min-h-[38px] px-3 rounded-xl text-xs font-bold flex items-center gap-1.5 transition active:scale-95 cursor-pointer border ${
                isActive
                  ? "bg-restro-green text-white border-restro-green shadow-xs"
                  : "bg-white dark:bg-zinc-800 text-slate-600 dark:text-zinc-300 border-slate-200 dark:border-zinc-700 hover:border-restro-green/50"
              }`}
            >
              <Icon size={15} />
              <span>{t(`print_settings.preview_tab_${id}`, label)}</span>
            </button>
          );
        })}
      </div>

      {/* Thermal paper stage */}
      <div className="flex justify-center py-4 px-2 rounded-xl bg-slate-200/60 dark:bg-zinc-950/60 overflow-x-auto">
        <div
          className={`w-full bg-white text-slate-900 font-mono rounded-sm shadow-xl border border-slate-200 transition-all duration-200 ${
            is58mm ? "max-w-[248px] text-[10px] p-3.5" : "max-w-[330px] text-[11px] p-5"
          }`}
        >
          {/* ─── 1. CUSTOMER RECEIPT (PAID) & 2. CUSTOMER BILL (UNPAID) ─── */}
          {(activeTab === "receipt" || activeTab === "bill") && (
            <div className="space-y-2.5">
              {showStoreDetails && (
                <div className="text-center space-y-1">
                  {storeLogo && (
                    <img
                      src={storeLogo}
                      alt={storeName}
                      className="w-10 h-10 mx-auto rounded-md object-cover grayscale"
                    />
                  )}
                  <p className="font-bold text-sm leading-tight font-sans">{storeName}</p>
                  <p className="text-[10px] text-slate-600 leading-snug">{storeAddress}</p>
                  <p className="text-[10px] text-slate-600">Tel: {storePhone}</p>
                </div>
              )}

              {header?.trim() && (
                <p className="text-center whitespace-pre-wrap text-[10px] text-slate-700 pt-1">
                  {header}
                </p>
              )}

              <div className="text-center py-1 border-y border-dashed border-slate-400">
                <p className="font-bold tracking-wider">
                  {activeTab === "bill" ? "GUEST BILL (UNPAID)" : "OFFICIAL RECEIPT"}
                </p>
              </div>

              <div className="space-y-0.5 text-[10px]">
                <div className="flex justify-between">
                  <span>{activeTab === "bill" ? "Bill #:" : "Invoice #:"}</span>
                  <span>{activeTab === "bill" ? "B-0042" : "INV-2026-0042"}</span>
                </div>
                <div className="flex justify-between">
                  <span>Date:</span>
                  <span>{nowStr}</span>
                </div>
                <div className="flex justify-between">
                  <span>Table:</span>
                  <span>Lounge Table A2</span>
                </div>
                {showCustomerDetails && (
                  <>
                    <div className="flex justify-between">
                      <span>Type:</span>
                      <span>Dine-In</span>
                    </div>
                    <div className="flex justify-between">
                      <span>Customer:</span>
                      <span>Walk-in Guest</span>
                    </div>
                  </>
                )}
              </div>

              <div className="border-t border-dashed border-slate-400 pt-2 space-y-2">
                {SAMPLE_ITEMS.map((item, idx) => (
                  <div key={idx} className="space-y-0.5">
                    <div className="flex justify-between font-bold">
                      <span className="truncate pr-2">{item.title}</span>
                      <span>{fmt(item.qty * item.price)}</span>
                    </div>
                    <div className="text-[10px] text-slate-600 flex justify-between">
                      <span>
                        {item.qty}x {fmt(item.price)}
                        {item.variant ? ` • ${item.variant}` : ""}
                      </span>
                    </div>
                    {item.addons.length > 0 && (
                      <p className="text-[10px] text-slate-500 pl-2">
                        + {item.addons.join(", ")}
                      </p>
                    )}
                    {showNotes && item.notes && (
                      <p className="text-[10px] italic text-slate-600 pl-2">
                        * {item.notes}
                      </p>
                    )}
                  </div>
                ))}
              </div>

              <div className="border-t border-dashed border-slate-400 pt-2 space-y-1">
                <div className="flex justify-between">
                  <span>Total Items</span>
                  <span>{TOTAL_SAMPLE_QTY}</span>
                </div>
                <div className="flex justify-between">
                  <span>Subtotal</span>
                  <span>{fmt(SAMPLE_SUBTOTAL)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Discount</span>
                  <span>-{fmt(SAMPLE_DISCOUNT)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Tax (10%)</span>
                  <span>{fmt(SAMPLE_TAX)}</span>
                </div>
                <div className="flex justify-between font-bold text-sm pt-1.5 border-t border-dashed border-slate-400">
                  <span>{activeTab === "bill" ? "AMOUNT DUE" : "TOTAL"}</span>
                  <span>{fmt(SAMPLE_TOTAL)}</span>
                </div>
                <div className="flex justify-between text-[10px] text-slate-600">
                  <span>Total (KHR)</span>
                  <span>{fmtKhr(SAMPLE_TOTAL)}</span>
                </div>
              </div>

              {activeTab === "receipt" ? (
                <div className="border-t border-dashed border-slate-400 pt-2 space-y-0.5 text-[10px]">
                  <div className="flex justify-between">
                    <span>Payment:</span>
                    <span className="font-bold">Cash</span>
                  </div>
                  <div className="flex justify-between">
                    <span>Tendered:</span>
                    <span>{fmt(20)}</span>
                  </div>
                  <div className="flex justify-between font-bold">
                    <span>Change:</span>
                    <span>{fmt(20 - SAMPLE_TOTAL)}</span>
                  </div>
                </div>
              ) : (
                <div className="border-t border-dashed border-slate-400 pt-2 text-center text-[10px] font-bold">
                  *** THIS IS NOT A FINAL RECEIPT ***
                </div>
              )}

              <div className="border-t border-dashed border-slate-400 pt-2 text-center text-[10px] text-slate-700 whitespace-pre-wrap">
                {footer?.trim() || "Thank you! Please visit again."}
              </div>
            </div>
          )}

          {/* ─── 3. KITCHEN ORDER TICKET (KOT) ─── */}
          {activeTab === "kot" && (
            <div className="space-y-2.5">
              <div className="text-center border-b-2 border-slate-900 pb-2">
                <p className="text-[10px] font-bold tracking-widest">KITCHEN TICKET</p>
                <p className="text-2xl font-black leading-tight my-1">#042</p>
                <p className="text-xs font-bold">BAR &amp; COFFEE STATION</p>
              </div>

              <div className="space-y-0.5 text-[10px] border-b border-dashed border-slate-400 pb-2">
                <div className="flex justify-between font-bold">
                  <span>DINE-IN</span>
                  <span>Lounge Table A2</span>
                </div>
                <div className="flex justify-between text-slate-600">
                  <span>Time: 09:42 AM</span>
                  <span>Staff: Sokha</span>
                </div>
              </div>

              <div className="space-y-2.5 py-1">
                {SAMPLE_ITEMS.map((item, idx) => (
                  <div key={idx} className="space-y-0.5">
                    <p className="font-black text-xs">
                      {item.qty} x {item.title}
                    </p>
                    {item.variant && (
                      <p className="text-[10px] pl-4 font-bold">• {item.variant}</p>
                    )}
                    {item.addons.map((a, i) => (
                      <p key={i} className="text-[10px] pl-4">
                        + {a}
                      </p>
                    ))}
                    {showNotes && item.notes && (
                      <p className="text-[10px] pl-4 font-bold uppercase">
                        &gt;&gt; NOTE: {item.notes}
                      </p>
                    )}
                  </div>
                ))}
              </div>

              <div className="border-t-2 border-slate-900 pt-2 flex justify-between font-black text-xs">
                <span>TOTAL QTY</span>
                <span>{TOTAL_SAMPLE_QTY}</span>
              </div>
            </div>
          )}

          {/* ─── 4. TABLE QR & PIN SLIP ─── */}
          {activeTab === "qr" && (
            <div className="space-y-3 text-center">
              <div>
                <p className="font-bold text-sm font-sans">{storeName}</p>
                <p className="text-[10px] text-slate-600">Scan to Order from Your Table</p>
              </div>

              <div className="border-y border-dashed border-slate-400 py-2">
                <p className="text-[10px] text-slate-500">TABLE</p>
                <p className="text-lg font-black font-sans">Lounge Table A2</p>
              </div>

              {/* Clean SVG QR placeholder */}
              <div className="w-32 h-32 mx-auto border-2 border-slate-900 rounded-md p-2 flex items-center justify-center bg-white">
                <IconQrcode size={96} stroke={1.4} className="text-slate-900" />
              </div>

              <div className="bg-slate-100 rounded-md py-2 px-3 border border-dashed border-slate-400">
                <p className="text-[10px] tracking-widest text-slate-600">TABLE PIN</p>
                <p className="text-2xl font-black tracking-[0.25em] pl-1">7472</p>
              </div>

              <p className="text-[10px] text-slate-500">
                Enter PIN when placing your order.
              </p>
            </div>
          )}

          {/* ─── 5. SHIFT / REGISTER Z-REPORT ─── */}
          {activeTab === "register" && (
            <div className="space-y-2.5">
              <div className="text-center border-b border-dashed border-slate-400 pb-2">
                <p className="font-bold text-sm font-sans">{storeName}</p>
                <p className="font-bold tracking-wider mt-0.5">SHIFT / Z-REPORT</p>
              </div>

              <div className="space-y-0.5 text-[10px] border-b border-dashed border-slate-400 pb-2">
                <div className="flex justify-between">
                  <span>Register:</span>
                  <span>Main Counter</span>
                </div>
                <div className="flex justify-between">
                  <span>Cashier:</span>
                  <span>Sokha</span>
                </div>
                <div className="flex justify-between">
                  <span>Opened:</span>
                  <span>21 Dec, 07:00 AM</span>
                </div>
                <div className="flex justify-between">
                  <span>Closed:</span>
                  <span>21 Dec, 03:00 PM</span>
                </div>
              </div>

              <div className="space-y-1 text-[10px] border-b border-dashed border-slate-400 pb-2">
                <p className="font-bold">SALES SUMMARY</p>
                <div className="flex justify-between">
                  <span>Orders Count</span>
                  <span>48</span>
                </div>
                <div className="flex justify-between">
                  <span>Cash Sales</span>
                  <span>{fmt(312.5)}</span>
                </div>
                <div className="flex justify-between">
                  <span>KHQR / ABA</span>
                  <span>{fmt(248.0)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Card</span>
                  <span>{fmt(85.0)}</span>
                </div>
                <div className="flex justify-between font-bold text-xs pt-1 border-t border-dashed border-slate-300">
                  <span>TOTAL SALES</span>
                  <span>{fmt(645.5)}</span>
                </div>
              </div>

              <div className="space-y-1 text-[10px]">
                <p className="font-bold">CASH DRAWER</p>
                <div className="flex justify-between">
                  <span>Opening Float</span>
                  <span>{fmt(100)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Cash Sales</span>
                  <span>{fmt(312.5)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Cash Drop</span>
                  <span>-{fmt(50)}</span>
                </div>
                <div className="flex justify-between font-bold pt-1 border-t border-dashed border-slate-300">
                  <span>Expected Cash</span>
                  <span>{fmt(362.5)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Counted Cash</span>
                  <span>{fmt(362.5)}</span>
                </div>
                <div className="flex justify-between font-bold text-emerald-700">
                  <span>Variance</span>
                  <span>{fmt(0)}</span>
                </div>
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
