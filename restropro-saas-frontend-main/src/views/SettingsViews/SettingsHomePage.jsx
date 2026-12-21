import React, { useState } from "react";
import { useNavigate } from "react-router-dom";
import {
  IconArmchair2,
  IconArrowUpRight,
  IconBook,
  IconBrandTelegram,
  IconMessage2,
  IconTruckDelivery,
  IconDeviceMobile,
  IconShieldExclamation,
  IconBed,
  IconChefHat,
  IconCreditCard,
  IconInfoSquareRounded,
  IconPrinter,
  IconReceiptTax,
  IconUsers,
  IconTag,
  IconAward,
  IconCashRegister,
  IconRefresh,
  IconLanguage,
  IconLayoutSidebarRight,
  IconWifi,
} from "@tabler/icons-react";
import { iconStroke } from "../../config/config";
import Page from "../../components/Page";
import { useTranslation } from "react-i18next";
import { useStoreSettings } from "../../controllers/settings.controller";

/* global __APP_VERSION__, __BUILD_TIME__ */
const APP_VERSION = typeof __APP_VERSION__ !== "undefined" ? __APP_VERSION__ : "dev";
const BUILD_TIME_LABEL =
  typeof __BUILD_TIME__ !== "undefined" ? new Date(__BUILD_TIME__).toLocaleString() : "-";

export default function SettingsHomePage() {
  const {t} = useTranslation();
  const navigate = useNavigate();
  const { data: storeSettings } = useStoreSettings();
  const isKitchenEnabled = storeSettings?.isKitchenEnabled !== false;
  const [isFlushing, setIsFlushing] = useState(false);

  // Clears the PWA service worker + Cache Storage so the browser fetches the
  // newest build. localStorage/cookies are kept so the user stays signed in.
  const handleFlushCache = async () => {
    if (!window.confirm(t("settings.flush_cache_confirm", "Clear browser cache and reload the app now?"))) return;
    setIsFlushing(true);
    try {
      if ("serviceWorker" in navigator) {
        const regs = await navigator.serviceWorker.getRegistrations();
        await Promise.all(regs.map((r) => r.unregister()));
      }
      if (window.caches) {
        const keys = await caches.keys();
        await Promise.all(keys.map((k) => caches.delete(k)));
      }
      sessionStorage.clear();
    } catch (err) {
      console.error("Cache flush failed", err);
    }
    // Cache-busting query forces a fresh fetch of index.html
    const url = new URL(window.location.href);
    url.searchParams.set("_v", Date.now().toString());
    window.location.replace(url.toString());
  };

  const rawSettingsCards = [
    {
      id: "store-details",
      title: t("settings.store_details", "Store Details"),
      description: t(
        "settings.desc_store_details",
        "Manage restaurant profile, logo, store address, contact details, and QR menu preferences."
      ),
      path: "/dashboard/settings/details",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconInfoSquareRounded stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "pos-layout",
      title: t("settings.pos_layout", "POS Layout"),
      description: t(
        "settings.desc_pos_layout",
        "Menu tile size, photos, price and category labels, and which side the order ticket sits on. Saved per device."
      ),
      path: "/dashboard/settings/pos-layout",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconLayoutSidebarRight stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "network-speed",
      title: t("settings.network_speed", "Internet Speed Test"),
      description: t(
        "settings.desc_network_speed",
        "Check if this location's internet is fast enough for POS, kitchen screens and waiter devices."
      ),
      path: "/dashboard/settings/network-speed",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconWifi stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "print-settings",
      title: t("settings.print_settings", "Print Settings"),
      description: t(
        "settings.desc_print_settings",
        "Configure receipt header/footer, thermal printer connections, KOT auto-print options."
      ),
      path: "/dashboard/settings/print-settings",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconPrinter stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "telegram-notifications",
      title: t("settings.telegram_notifications", "Telegram Notifications"),
      description: t(
        "settings.desc_telegram_notifications",
        "Configure Telegram bot token, group chat IDs, order dispatch tickets, and daily EOD summary reports."
      ),
      path: "/dashboard/settings/telegram",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconBrandTelegram stroke={iconStroke} className="w-6 h-6 text-[#229ED9]" />,
    },
    {
      id: "sms-waitlist",
      title: t("settings.sms_waitlist", "SMS for Waitlist"),
      description: t(
        "settings.desc_sms_waitlist",
        "Connect your PlasGate account to text walk-in guests when their table is ready."
      ),
      path: "/dashboard/settings/sms",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconMessage2 stroke={iconStroke} className="w-6 h-6 text-[#59A352]" />,
    },
    {
      id: "online-ordering",
      title: t("settings.online_ordering", "Mobile App Ordering"),
      description: t(
        "settings.desc_online_ordering",
        "Configure white-label Flutter app pickup & delivery, distance fee tiers, operating hours, and ABA PayWay / COD."
      ),
      path: "/dashboard/settings/online-ordering",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconDeviceMobile stroke={iconStroke} className="w-6 h-6 text-rose-500" />,
    },
    {
      id: "hotel-pms",
      title: t("settings.hotel_pms", "Hotel PMS"),
      description: t(
        "settings.desc_hotel_pms",
        "Connect a hotel PMS for Room Service orders and Charge to Room payments on guest bills."
      ),
      path: "/dashboard/settings/hotel-pms",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconBed stroke={iconStroke} className="w-6 h-6 text-[#7C3AED]" />,
    },
    {
      id: "thermal-printers",
      title: t("settings.thermal_printers", "Thermal Printers (LAN / TCP)"),
      description: t(
        "settings.desc_thermal_printers",
        "Manage network ESC/POS thermal printers, configure IP & Port 9100, paper size, auto-cut, and test connectivity."
      ),
      path: "/dashboard/settings/thermal-printers",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconPrinter stroke={iconStroke} className="w-6 h-6 text-emerald-600" />,
    },
    {
      id: "kitchen-stations",
      title: t("settings.kitchen_stations", "Kitchen Stations"),
      description: t(
        "settings.desc_kitchen_stations",
        "Configure multiple prep stations (Hot Kitchen, Bar, Grill) and route thermal KOT printers."
      ),
      path: "/dashboard/settings/kitchen-stations",
      category: t("settings.cat_general_operations", "General & Operations"),
      icon: <IconChefHat stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "tables-seating",
      title: t("settings.tables", "Tables & Seating"),
      description: t(
        "settings.desc_tables",
        "Define floor plan layouts, dining areas, table numbers, and seating capacities."
      ),
      path: "/dashboard/settings/tables",
      category: t("settings.cat_dining_layout", "Dining & Layout"),
      icon: <IconArmchair2 stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "table-assignments",
      title: t("settings.table_assignments", "Table Assignments"),
      description: t(
        "settings.desc_table_assignments",
        "Assign waitstaff and servers to designated dining sections or specific tables."
      ),
      path: "/dashboard/settings/table-assignments",
      category: t("settings.cat_dining_layout", "Dining & Layout"),
      icon: <IconUsers stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "menu-items",
      title: t("settings.menu_items", "Menu Items"),
      description: t(
        "settings.desc_menu_items",
        "Organize categories, food items, price list, variant options, and item availability."
      ),
      path: "/dashboard/settings/menu-items",
      category: t("settings.cat_menu_catalog", "Menu & Catalog"),
      icon: <IconBook stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "menu-languages",
      title: t("settings.menu_languages", "Menu Languages"),
      description: t(
        "settings.desc_menu_languages",
        "Translate item, category, variant and add-on names, and choose the language shown on screen, receipts and kitchen tickets."
      ),
      path: "/dashboard/settings/menu-languages",
      category: t("settings.cat_menu_catalog", "Menu & Catalog"),
      icon: <IconLanguage stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "tax-setup",
      title: t("settings.tax_setup", "Tax Setup"),
      description: t(
        "settings.desc_tax_setup",
        "Configure GST, VAT, service taxes, and select inclusive or exclusive tax modes."
      ),
      path: "/dashboard/settings/tax-setup",
      category: t("settings.cat_finance_tax", "Finance & Tax"),
      icon: <IconReceiptTax stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "promotions-marketing",
      title: t("settings.promotions_marketing_title", "Promotions & Marketing"),
      description: t(
        "settings.promotions_marketing_desc",
        "Manage happy hours, discount coupons, BOGO deals, and automatic order/item discounts."
      ),
      path: "/dashboard/promotions",
      category: t("settings.category_marketing", "Marketing & Discounts"),
      icon: <IconTag stroke={iconStroke} className="w-6 h-6 text-emerald-600" />,
    },
    {
      id: "loyalty-rewards",
      title: t("settings.loyalty_rewards", "Loyalty & Rewards"),
      description: t(
        "settings.desc_loyalty_rewards",
        "Configure points earning rules, cash redemption conversion rate, minimum point thresholds, and member tiers."
      ),
      path: "/dashboard/settings/loyalty",
      category: t("settings.category_marketing", "Marketing & Discounts"),
      icon: <IconAward stroke={iconStroke} className="w-6 h-6 text-amber-500" />,
    },
    {
      id: "payment-types",
      title: t("settings.payment_types", "Payment Types"),
      description: t(
        "settings.desc_payment_types",
        "Enable Cash, Credit/Debit Card, UPI, online payment gateways, and custom payment options."
      ),
      path: "/dashboard/settings/payment-types",
      category: t("settings.cat_finance_tax", "Finance & Tax"),
      icon: <IconCreditCard stroke={iconStroke} className="w-6 h-6" />,
    },
    {
      id: "staff-alerts",
      title: t("settings.staff_alerts", "Unusual Staff Activity"),
      description: t(
        "settings.desc_staff_alerts",
        "Telegram alert at closing time when someone voids, refunds, discounts or comps far more than usual."
      ),
      path: "/dashboard/settings/staff-alerts",
      category: t("settings.cat_finance_tax", "Finance & Tax"),
      icon: <IconShieldExclamation stroke={iconStroke} className="w-6 h-6 text-amber-500" />,
    },
    {
      id: "delivery-apps",
      title: t("settings.delivery_apps", "Delivery Apps"),
      description: t(
        "settings.desc_delivery_apps",
        "Grab, Foodpanda, Nham24 and others: app price markup, commission and the payment type each app pays with."
      ),
      path: "/dashboard/settings/delivery-apps",
      category: t("settings.cat_finance_tax", "Finance & Tax"),
      icon: <IconTruckDelivery stroke={iconStroke} className="w-6 h-6 text-orange-500" />,
    },
    {
      id: "registers",
      title: t("settings.registers", "Registers & Cash"),
      description: t(
        "settings.desc_registers",
        "Tills, opening floats, blind close, cash variance limits, refunds approval, Z reports and business-day close."
      ),
      path: "/dashboard/settings/registers",
      category: t("settings.cat_finance_tax", "Finance & Tax"),
      icon: <IconCashRegister stroke={iconStroke} className="w-6 h-6" />,
    },
  ];

  const settingsCards = rawSettingsCards.filter((card) => {
    if (card.id === "kitchen-stations" && !isKitchenEnabled) {
      return false;
    }
    return true;
  });

  return (
    <Page className="p-3 md:p-5 max-w-7xl mx-auto space-y-3">
      {/* Settings Card Grid */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-3">
        {settingsCards.map((card) => (
          <div
            key={card.id}
            onClick={() => navigate(card.path)}
            className="rounded-2xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-3.5 hover:border-[#59A352] dark:hover:border-[#59A352]/50 transition-all duration-150 group cursor-pointer flex flex-col justify-between min-h-[96px] active:scale-[0.98]"
          >
            <div>
              {/* Card Top Header */}
              <div className="flex items-start justify-between gap-2">
                <div className="flex items-center gap-2.5 min-w-0">
                  <div className="w-9 h-9 rounded-xl flex items-center justify-center bg-gray-100 dark:bg-[#333] text-[#59A352] group-hover:bg-[#59A352] group-hover:text-white transition-colors shrink-0 [&>svg]:w-[18px] [&>svg]:h-[18px]">
                    {card.icon}
                  </div>
                  <div className="min-w-0">
                    <h3 className="font-bold text-sm text-restro-green-dark dark:text-white group-hover:text-[#59A352] transition-colors leading-tight truncate">
                      {card.title}
                    </h3>
                    <span className="text-[10px] font-medium text-slate-400 dark:text-gray-500 block truncate">
                      {card.category}
                    </span>
                  </div>
                </div>

                {/* Top Right Action Arrow Icon */}
                <div className="p-0.5 text-slate-300 group-hover:text-[#59A352] transition-all transform group-hover:translate-x-0.5 group-hover:-translate-y-0.5 shrink-0">
                  <IconArrowUpRight stroke={iconStroke} className="w-4 h-4" />
                </div>
              </div>

              {/* Short Description */}
              <p className="text-[11px] text-slate-500 dark:text-gray-400 mt-2 leading-snug line-clamp-2">
                {card.description}
              </p>
            </div>
          </div>
        ))}
      </div>

      {/* App Version & Browser Cache */}
      <div className="rounded-2xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] px-4 py-3 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="flex items-center gap-3 min-w-0">
          <div className="w-9 h-9 rounded-xl flex items-center justify-center bg-gray-100 dark:bg-[#333] text-[#59A352] shrink-0">
            <IconInfoSquareRounded stroke={iconStroke} className="w-5 h-5" />
          </div>
          <div className="min-w-0">
            <h3 className="font-bold text-sm text-restro-green-dark dark:text-white leading-tight">
              {t("settings.app_version", "App Version")}{" "}
              <span className="text-[#59A352]">v{APP_VERSION}</span>
              <span className="text-[10px] font-medium text-slate-400 dark:text-gray-500 ml-2">
                {t("settings.build_time", "Build")}: {BUILD_TIME_LABEL}
              </span>
            </h3>
            <p className="text-[11px] text-slate-500 dark:text-gray-400 mt-0.5 leading-snug truncate">
              {t(
                "settings.desc_flush_cache",
                "Not seeing the latest update? Clear the browser cache to download the newest version. You stay signed in."
              )}
            </p>
          </div>
        </div>
        <button
          type="button"
          onClick={handleFlushCache}
          disabled={isFlushing}
          className="min-h-[38px] px-4 rounded-xl bg-[#59A352] hover:bg-[#4c8e46] text-white font-semibold text-xs flex items-center justify-center gap-1.5 active:scale-95 transition-all disabled:opacity-60 shrink-0 cursor-pointer"
        >
          <IconRefresh stroke={iconStroke} className={`w-4 h-4 ${isFlushing ? "animate-spin" : ""}`} />
          {isFlushing
            ? t("settings.flushing_cache", "Clearing...")
            : t("settings.flush_cache", "Clear Cache & Reload")}
        </button>
      </div>
    </Page>
  );
}
