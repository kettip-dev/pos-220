import React, { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { toast } from "react-hot-toast";
import clsx from "clsx";
import {
  IconArrowLeft,
  IconDeviceMobile,
  IconMapPin,
  IconPlus,
  IconTrash,
  IconClock,
  IconCreditCard,
  IconCopy,
  IconCheck,
  IconRefresh,
  IconDeviceFloppy,
} from "@tabler/icons-react";
import Page from "../../components/Page";
import { iconStroke } from "../../config/config";
import {
  useOnlineOrderingSettings,
  saveOnlineOrderingSettings,
} from "../../controllers/online_orders.controller";
import MobileBannersSection from "./MobileBannersSection";

const inputClass =
  "w-full h-[46px] px-4 rounded-2xl bg-gray-50 dark:bg-[#1e1e1e] border border-gray-200 dark:border-gray-700 text-sm text-slate-900 dark:text-white focus:outline-none focus:border-[#59A352]";
const labelClass =
  "block text-xs font-bold uppercase tracking-wider text-slate-600 dark:text-gray-300 mb-1.5";

const DAYS = [
  { key: "mon", label: "Monday" },
  { key: "tue", label: "Tuesday" },
  { key: "wed", label: "Wednesday" },
  { key: "thu", label: "Thursday" },
  { key: "fri", label: "Friday" },
  { key: "sat", label: "Saturday" },
  { key: "sun", label: "Sunday" },
];

export default function OnlineOrderingSettingsPage() {
  const { settings, storeCode, isLoading, mutate } = useOnlineOrderingSettings();
  const [form, setForm] = useState(null);
  const [apiKeyInput, setApiKeyInput] = useState("");
  const [saving, setSaving] = useState(false);
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    if (settings && !form) {
      setForm({
        ...settings,
        store_lat: settings.store_lat ?? "",
        store_lng: settings.store_lng ?? "",
      });
    }
  }, [settings, form]);

  const setField = (key, val) => setForm((prev) => ({ ...prev, [key]: val }));

  const updateTier = (idx, key, val) => {
    setForm((prev) => {
      const next = [...(prev.delivery_fee_tiers || [])];
      next[idx] = { ...next[idx], [key]: val };
      return { ...prev, delivery_fee_tiers: next };
    });
  };

  const addTier = () => {
    setForm((prev) => {
      const list = prev.delivery_fee_tiers || [];
      const lastKm = list.length ? Number(list[list.length - 1].max_km || 0) : 0;
      return {
        ...prev,
        delivery_fee_tiers: [...list, { max_km: lastKm + 3, fee: 2 }],
      };
    });
  };

  const removeTier = (idx) => {
    setForm((prev) => ({
      ...prev,
      delivery_fee_tiers: (prev.delivery_fee_tiers || []).filter((_, i) => i !== idx),
    }));
  };

  const updateHours = (dayKey, key, val) => {
    setForm((prev) => ({
      ...prev,
      operating_hours: {
        ...(prev.operating_hours || {}),
        [dayKey]: {
          ...(prev.operating_hours?.[dayKey] || { enabled: true, open: "08:00", close: "22:00" }),
          [key]: val,
        },
      },
    }));
  };

  const handleCopyStoreCode = () => {
    if (!storeCode) return;
    navigator.clipboard?.writeText(storeCode);
    setCopied(true);
    toast.success("Store code copied for Flutter brand config!");
    setTimeout(() => setCopied(false), 1800);
  };

  const handleSave = async (e) => {
    e.preventDefault();
    if (!form) return;
    setSaving(true);
    try {
      const payload = {
        ...form,
        delivery_fee_tiers: (form.delivery_fee_tiers || []).map((t) => ({
          max_km: Number(t.max_km || 0),
          fee: Number(t.fee || 0),
        })),
      };
      if (apiKeyInput.trim()) {
        payload.payment_api_key = apiKeyInput.trim();
      }
      await saveOnlineOrderingSettings(payload);
      setApiKeyInput("");
      await mutate();
      toast.success("Mobile App & Online Ordering settings saved!");
    } catch (err) {
      toast.error(err?.response?.data?.message || "Failed to save settings");
    } finally {
      setSaving(false);
    }
  };

  if (isLoading || !form) {
    return (
      <Page className="p-6 flex items-center justify-center min-h-[50vh]">
        <IconRefresh className="w-7 h-7 animate-spin text-[#59A352]" />
      </Page>
    );
  }

  return (
    <Page className="p-4 md:p-8 max-w-4xl mx-auto space-y-6 pb-20">
      {/* Header */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-3">
          <Link
            to="/dashboard/settings"
            className="w-[42px] h-[42px] rounded-2xl flex items-center justify-center bg-gray-100 dark:bg-[#333] hover:bg-gray-200 dark:hover:bg-[#444] text-slate-600 dark:text-gray-300 active:scale-95 shrink-0"
          >
            <IconArrowLeft stroke={iconStroke} className="w-5 h-5" />
          </Link>
          <div>
            <h1 className="text-2xl font-black text-restro-green-dark dark:text-white">
              Mobile App Ordering (Pickup & Delivery)
            </h1>
            <p className="text-sm text-slate-500 dark:text-gray-400">
              Configure your white-label Flutter app, delivery radius & fees, operating hours, and ABA PayWay / COD checkout.
            </p>
          </div>
        </div>
        <Link
          to="/dashboard/online-orders"
          className="flex h-[44px] items-center gap-2 rounded-2xl border border-gray-200 dark:border-gray-700 bg-white dark:bg-[#252525] px-4 text-sm font-bold text-slate-800 dark:text-white hover:bg-gray-50 active:scale-95"
        >
          <IconDeviceMobile size={18} stroke={iconStroke} />
          Open Live Queue
        </Link>
      </div>

      {/* Store Code Banner for White-Label Flutter Build */}
      <div className="rounded-3xl border border-emerald-200 dark:border-emerald-900/50 bg-emerald-50/60 dark:bg-emerald-950/20 p-4 flex flex-wrap items-center justify-between gap-3">
        <div>
          <p className="text-xs font-bold uppercase tracking-wider text-emerald-700 dark:text-emerald-400">
            White-Label Flutter App Store Code
          </p>
          <p className="text-sm font-mono font-bold text-slate-900 dark:text-white mt-0.5 break-all">
            {storeCode || "Unavailable"}
          </p>
          <p className="text-xs text-slate-500 dark:text-gray-400 mt-0.5">
            Set <code className="font-mono">STORE_CODE</code> in <code className="font-mono">restropro-mobile-app/brands/*.json</code> to link this restaurant.
          </p>
        </div>
        <button
          type="button"
          onClick={handleCopyStoreCode}
          className="h-[42px] px-4 rounded-2xl bg-emerald-600 text-white text-sm font-bold flex items-center gap-2 hover:bg-emerald-700 active:scale-95"
        >
          {copied ? <IconCheck size={18} /> : <IconCopy size={18} />}
          {copied ? "Copied" : "Copy Code"}
        </button>
      </div>

      <form onSubmit={handleSave} className="space-y-6">
        {/* General & Fulfillment Switches */}
        <section className="rounded-3xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-5 space-y-4">
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white flex items-center gap-2">
            <IconDeviceMobile size={20} stroke={iconStroke} className="text-[#59A352]" />
            Store Status & Fulfillment
          </h2>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            {[
              {
                key: "is_enabled",
                title: "Enable Mobile App Ordering",
                desc: "Allow customers to browse & submit Pickup/Delivery orders.",
              },
              {
                key: "auto_accept_to_kitchen",
                title: "Auto-Accept to Kitchen (KDS)",
                desc: "Skip Cashier Approval Queue and fire directly to KDS.",
              },
              {
                key: "pickup_enabled",
                title: "Enable Self-Pickup",
                desc: "Customers can order ahead and collect at the counter.",
              },
              {
                key: "delivery_enabled",
                title: "Enable Delivery",
                desc: "Customers can pin their map address for restaurant delivery.",
              },
            ].map((item) => (
              <label
                key={item.key}
                className={clsx(
                  "flex items-center justify-between gap-3 p-3.5 rounded-2xl border cursor-pointer transition-all active:scale-[0.99] min-h-[64px]",
                  form[item.key]
                    ? "border-emerald-400/70 bg-emerald-50/40 dark:bg-emerald-950/20"
                    : "border-gray-200 dark:border-gray-700 bg-gray-50/50 dark:bg-[#1e1e1e]"
                )}
              >
                <div>
                  <div className="text-sm font-bold text-slate-900 dark:text-white">{item.title}</div>
                  <div className="text-xs text-slate-500 dark:text-gray-400">{item.desc}</div>
                </div>
                <input
                  type="checkbox"
                  checked={Boolean(form[item.key])}
                  onChange={(e) => setField(item.key, e.target.checked)}
                  className="toggle toggle-success shrink-0"
                />
              </label>
            ))}
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-4 gap-4 pt-2">
            <div>
              <label className={labelClass}>Default Prep Time (min)</label>
              <input
                type="number"
                min={5}
                max={180}
                value={form.prep_time_minutes}
                onChange={(e) => setField("prep_time_minutes", e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label className={labelClass}>Slot Interval (min)</label>
              <input
                type="number"
                min={5}
                max={60}
                step={5}
                value={form.slot_interval_minutes}
                onChange={(e) => setField("slot_interval_minutes", e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label className={labelClass}>Max Pre-Order Days</label>
              <input
                type="number"
                min={1}
                max={7}
                value={form.max_schedule_days}
                onChange={(e) => setField("max_schedule_days", e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label className={labelClass}>Min Order Amount ($)</label>
              <input
                type="number"
                min={0}
                step="0.5"
                value={form.min_order_amount}
                onChange={(e) => setField("min_order_amount", e.target.value)}
                className={inputClass}
              />
            </div>
          </div>
        </section>

        {/* Delivery Coordinates & Distance Fee Tiers */}
        <section className="rounded-3xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-5 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-base font-extrabold text-slate-900 dark:text-white flex items-center gap-2">
              <IconMapPin size={20} stroke={iconStroke} className="text-rose-500" />
              Store Location & Distance Delivery Fees
            </h2>
            <button
              type="button"
              onClick={addTier}
              className="h-[42px] px-3.5 rounded-xl border border-gray-200 dark:border-gray-700 text-xs font-bold flex items-center gap-1.5 hover:bg-gray-50 dark:hover:bg-[#333] active:scale-95"
            >
              <IconPlus size={16} /> Add Distance Tier
            </button>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
            <div>
              <label className={labelClass}>Store Latitude (e.g. 11.5564)</label>
              <input
                type="number"
                step="0.000001"
                placeholder="11.556374"
                value={form.store_lat}
                onChange={(e) => setField("store_lat", e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label className={labelClass}>Store Longitude (e.g. 104.9282)</label>
              <input
                type="number"
                step="0.000001"
                placeholder="104.928209"
                value={form.store_lng}
                onChange={(e) => setField("store_lng", e.target.value)}
                className={inputClass}
              />
            </div>
            <div>
              <label className={labelClass}>Max Delivery Radius (km)</label>
              <input
                type="number"
                min={0.5}
                max={100}
                step="0.5"
                value={form.max_delivery_radius_km}
                onChange={(e) => setField("max_delivery_radius_km", e.target.value)}
                className={inputClass}
              />
            </div>
          </div>

          <div className="space-y-2.5 pt-1">
            <label className={labelClass}>Distance-Based Delivery Fee Tiers</label>
            {(form.delivery_fee_tiers || []).map((tier, idx) => (
              <div key={idx} className="flex flex-wrap items-center gap-3">
                <div className="flex-1 min-w-[140px]">
                  <div className="text-[11px] text-slate-500 mb-1">Up to Distance (km)</div>
                  <input
                    type="number"
                    min={0.5}
                    step="0.5"
                    value={tier.max_km}
                    onChange={(e) => updateTier(idx, "max_km", e.target.value)}
                    className={inputClass}
                  />
                </div>
                <div className="flex-1 min-w-[140px]">
                  <div className="text-[11px] text-slate-500 mb-1">Delivery Fee (USD, 0 = Free)</div>
                  <input
                    type="number"
                    min={0}
                    step="0.25"
                    value={tier.fee}
                    onChange={(e) => updateTier(idx, "fee", e.target.value)}
                    className={inputClass}
                  />
                </div>
                <button
                  type="button"
                  onClick={() => removeTier(idx)}
                  className="mt-5 w-[44px] h-[44px] rounded-2xl flex items-center justify-center bg-rose-50 dark:bg-rose-950/30 text-rose-600 hover:bg-rose-100 active:scale-95"
                  title="Remove tier"
                >
                  <IconTrash size={18} />
                </button>
              </div>
            ))}
          </div>
        </section>

        {/* Payment Methods (COD + ABA PayWay) */}
        <section className="rounded-3xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-5 space-y-4">
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white flex items-center gap-2">
            <IconCreditCard size={20} stroke={iconStroke} className="text-blue-600" />
            Payment Methods (COD & Pluggable Gateway)
          </h2>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <label className="flex items-center justify-between gap-3 p-3.5 rounded-2xl border border-gray-200 dark:border-gray-700 cursor-pointer min-h-[60px]">
              <div>
                <div className="text-sm font-bold text-slate-900 dark:text-white">
                  Pay on Pickup / Cash on Delivery
                </div>
                <div className="text-xs text-slate-500">Cashier settles payment in POS upon handover.</div>
              </div>
              <input
                type="checkbox"
                checked={Boolean(form.cod_enabled)}
                onChange={(e) => setField("cod_enabled", e.target.checked)}
                className="toggle toggle-success"
              />
            </label>

            <label className="flex items-center justify-between gap-3 p-3.5 rounded-2xl border border-gray-200 dark:border-gray-700 cursor-pointer min-h-[60px]">
              <div>
                <div className="text-sm font-bold text-slate-900 dark:text-white">
                  Online Pre-Payment (KHQR / ABA PayWay)
                </div>
                <div className="text-xs text-slate-500">Generate dynamic KHQR & ABA Mobile deeplink.</div>
              </div>
              <input
                type="checkbox"
                checked={Boolean(form.online_payment_enabled)}
                onChange={(e) => setField("online_payment_enabled", e.target.checked)}
                className="toggle toggle-success"
              />
            </label>
          </div>

          {form.online_payment_enabled && (
            <div className="p-4 rounded-2xl bg-gray-50 dark:bg-[#1e1e1e] border border-gray-200 dark:border-gray-700 space-y-4">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex-1 min-w-[200px]">
                  <label className={labelClass}>Payment Provider</label>
                  <select
                    value={form.payment_provider}
                    onChange={(e) => setField("payment_provider", e.target.value)}
                    className={inputClass}
                  >
                    {(form.available_payment_gateways || [{ id: "aba_payway", name: "ABA PayWay (KHQR & ABA Mobile)" }]).map(
                      (gw) => (
                        <option key={gw.id} value={gw.id}>
                          {gw.name}
                        </option>
                      )
                    )}
                  </select>
                </div>
                <label className="flex items-center gap-3 pt-5 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={Boolean(form.payment_sandbox)}
                    onChange={(e) => setField("payment_sandbox", e.target.checked)}
                    className="toggle toggle-warning"
                  />
                  <span className="text-sm font-bold text-slate-700 dark:text-gray-200">
                    Sandbox / Test Mode
                  </span>
                </label>
              </div>

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                <div>
                  <label className={labelClass}>ABA PayWay Merchant ID</label>
                  <input
                    type="text"
                    placeholder="e.g. ec123456"
                    value={form.payment_merchant_id || ""}
                    onChange={(e) => setField("payment_merchant_id", e.target.value)}
                    className={inputClass}
                  />
                </div>
                <div>
                  <label className={labelClass}>
                    ABA PayWay API Key {form.has_payment_api_key ? "(Saved — leave blank to keep)" : ""}
                  </label>
                  <input
                    type="password"
                    placeholder={form.has_payment_api_key ? "••••••••••••••••" : "Enter HMAC API key"}
                    value={apiKeyInput}
                    onChange={(e) => setApiKeyInput(e.target.value)}
                    className={inputClass}
                  />
                </div>
              </div>
              <p className="text-xs text-slate-500">
                Leave credentials blank while Sandbox Mode is enabled to use simulated KHQR testing in the Flutter app.
              </p>
            </div>
          )}
        </section>

        {/* Operating Hours */}
        <section className="rounded-3xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-5 space-y-3">
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white flex items-center gap-2">
            <IconClock size={20} stroke={iconStroke} className="text-amber-500" />
            Online Ordering Operating Hours (Cambodia UTC+7)
          </h2>

          <div className="divide-y divide-gray-100 dark:divide-gray-800">
            {DAYS.map(({ key, label }) => {
              const cfg = form.operating_hours?.[key] || { enabled: true, open: "08:00", close: "22:00" };
              return (
                <div key={key} className="py-2.5 flex flex-wrap items-center justify-between gap-3">
                  <label className="flex items-center gap-3 min-w-[140px] cursor-pointer">
                    <input
                      type="checkbox"
                      checked={Boolean(cfg.enabled)}
                      onChange={(e) => updateHours(key, "enabled", e.target.checked)}
                      className="checkbox checkbox-success checkbox-sm"
                    />
                    <span className="text-sm font-bold text-slate-800 dark:text-gray-200">{label}</span>
                  </label>
                  <div className="flex items-center gap-2">
                    <input
                      type="time"
                      disabled={!cfg.enabled}
                      value={cfg.open || "08:00"}
                      onChange={(e) => updateHours(key, "open", e.target.value)}
                      className="h-[42px] px-3 rounded-xl bg-gray-50 dark:bg-[#1e1e1e] border border-gray-200 dark:border-gray-700 text-sm disabled:opacity-40"
                    />
                    <span className="text-xs font-bold text-slate-400">to</span>
                    <input
                      type="time"
                      disabled={!cfg.enabled}
                      value={cfg.close || "22:00"}
                      onChange={(e) => updateHours(key, "close", e.target.value)}
                      className="h-[42px] px-3 rounded-xl bg-gray-50 dark:bg-[#1e1e1e] border border-gray-200 dark:border-gray-700 text-sm disabled:opacity-40"
                    />
                  </div>
                </div>
              );
            })}
          </div>
        </section>

        <MobileBannersSection
          banners={form.banners || []}
          onChange={(change) => setForm((prev) => ({ ...prev, banners: change(prev.banners || []) }))}
        />

        {/* Brand Color */}
        <section className="rounded-3xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-5 space-y-4">
          <h2 className="text-base font-extrabold text-slate-900 dark:text-white">
            White-Label App Accent Color
          </h2>
          <div className="flex items-center gap-3">
            <input
              type="color"
              value={form.brand_primary_color || "#E11D48"}
              onChange={(e) => setField("brand_primary_color", e.target.value)}
              className="w-12 h-12 rounded-xl border border-gray-200 cursor-pointer"
            />
            <input
              type="text"
              value={form.brand_primary_color || "#E11D48"}
              onChange={(e) => setField("brand_primary_color", e.target.value)}
              className={clsx(inputClass, "max-w-[180px] font-mono")}
            />
          </div>
        </section>

        {/* Sticky Save Footer */}
        <div className="sticky bottom-4 z-10 flex justify-end">
          <button
            type="submit"
            disabled={saving}
            className="h-[52px] px-6 rounded-2xl bg-[#59A352] hover:bg-[#4a8b44] text-white font-bold text-sm shadow-lg flex items-center gap-2 active:scale-95 disabled:opacity-60"
          >
            <IconDeviceFloppy size={20} stroke={iconStroke} />
            {saving ? "Saving..." : "Save Mobile Ordering Settings"}
          </button>
        </div>
      </form>
    </Page>
  );
}
