import React, { useContext, useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { toast } from "react-hot-toast";
import clsx from "clsx";
import {
  IconDeviceMobile,
  IconTruckDelivery,
  IconShoppingBag,
  IconCheck,
  IconX,
  IconClock,
  IconMapPin,
  IconPhone,
  IconPlayerPause,
  IconPlayerPlay,
  IconRefresh,
  IconSettings,
  IconExternalLink,
  IconChefHat,
  IconCash,
} from "@tabler/icons-react";
import Page from "../components/Page";
import { iconStroke } from "../config/config";
import { SocketContext } from "../contexts/SocketContext";
import { getUserDetailsInLocalStorage } from "../helpers/UserDetails";
import {
  useOnlineOrders,
  toggleOnlineOrderingPause,
  approveOnlineOrder,
  rejectOnlineOrder,
  updateOnlineOrderStatus,
} from "../controllers/online_orders.controller";

const STATUS_TABS = [
  { key: "active", label: "Active Queue" },
  { key: "pending", label: "Needs Approval" },
  { key: "completed", label: "Completed" },
  { key: "all", label: "All Orders" },
];

const STATUS_BADGE = {
  pending_payment: "bg-slate-100 text-slate-600 dark:bg-zinc-800 dark:text-zinc-300",
  pending_approval: "bg-amber-100 text-amber-800 dark:bg-amber-950/60 dark:text-amber-300",
  confirmed: "bg-blue-100 text-blue-800 dark:bg-blue-950/60 dark:text-blue-300",
  preparing: "bg-indigo-100 text-indigo-800 dark:bg-indigo-950/60 dark:text-indigo-300",
  ready: "bg-emerald-100 text-emerald-800 dark:bg-emerald-950/60 dark:text-emerald-300",
  out_for_delivery: "bg-purple-100 text-purple-800 dark:bg-purple-950/60 dark:text-purple-300",
  delivered: "bg-teal-100 text-teal-800 dark:bg-teal-950/60 dark:text-teal-300",
  completed: "bg-gray-100 text-gray-700 dark:bg-zinc-800 dark:text-zinc-300",
  rejected: "bg-rose-100 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300",
  cancelled: "bg-rose-100 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300",
};

const STATUS_LABEL = {
  pending_payment: "Awaiting Payment",
  pending_approval: "Pending Approval",
  confirmed: "Confirmed",
  preparing: "Preparing",
  ready: "Ready",
  out_for_delivery: "Out for Delivery",
  delivered: "Delivered",
  completed: "Completed",
  rejected: "Rejected",
  cancelled: "Cancelled",
};

export default function OnlineOrdersPage() {
  const user = getUserDetailsInLocalStorage();
  const { socket, isSocketConnected } = useContext(SocketContext);

  const [tab, setTab] = useState("active");
  const { orders, isEnabled, isPaused, isLoading, mutate } = useOnlineOrders({ status: tab });
  const [busyId, setBusyId] = useState(null);
  const [dispatchModal, setDispatchModal] = useState(null); // { order, driverName, driverPhone }
  const [rejectModal, setRejectModal] = useState(null); // { order, reason }
  const [etaSelection, setEtaSelection] = useState({}); // { [orderId]: 25 }

  useEffect(() => {
    if (!isSocketConnected || !socket || !user?.tenant_id) return;
    const audio = new Audio("/new_order_sound.mp3");
    socket.emit("authenticate", user.tenant_id);

    const onNewOrder = (order) => {
      audio.play().catch(() => {});
      toast.success(`New mobile ${order?.fulfillment_type || ""} order ${order?.order_number || ""}!`, {
        duration: 5000,
      });
      mutate();
    };
    const onUpdated = () => mutate();

    socket.on("new_online_order", onNewOrder);
    socket.on("online_order_updated", onUpdated);
    socket.on("online_ordering_settings_updated", onUpdated);

    return () => {
      socket.off("new_online_order", onNewOrder);
      socket.off("online_order_updated", onUpdated);
      socket.off("online_ordering_settings_updated", onUpdated);
    };
  }, [isSocketConnected, socket, user?.tenant_id, mutate]);

  const handleTogglePause = async () => {
    try {
      await toggleOnlineOrderingPause(!isPaused, !isPaused ? "Busy rush — back soon" : "");
      await mutate();
      toast.success(!isPaused ? "Online orders paused" : "Online orders resumed");
    } catch (err) {
      toast.error(err?.response?.data?.message || "Could not update pause state");
    }
  };

  const handleApprove = async (order) => {
    setBusyId(order.id);
    try {
      const eta = Number(etaSelection[order.id] || order.eta_minutes || 25);
      await approveOnlineOrder(order.id, eta);
      await mutate();
      toast.success(`Order ${order.order_number} sent to Kitchen (ETA ${eta}m)`);
    } catch (err) {
      toast.error(err?.response?.data?.message || "Failed to accept order");
    } finally {
      setBusyId(null);
    }
  };

  const handleConfirmReject = async () => {
    if (!rejectModal) return;
    setBusyId(rejectModal.order.id);
    try {
      await rejectOnlineOrder(rejectModal.order.id, rejectModal.reason || "Declined by store");
      setRejectModal(null);
      await mutate();
      toast.success("Order rejected and customer notified");
    } catch (err) {
      toast.error(err?.response?.data?.message || "Failed to reject order");
    } finally {
      setBusyId(null);
    }
  };

  const handleStatusUpdate = async (order, nextStatus, extra = {}) => {
    setBusyId(order.id);
    try {
      await updateOnlineOrderStatus(order.id, { status: nextStatus, ...extra });
      setDispatchModal(null);
      await mutate();
      toast.success(`Order ${order.order_number} marked ${STATUS_LABEL[nextStatus] || nextStatus}`);
    } catch (err) {
      toast.error(err?.response?.data?.message || "Failed to update status");
    } finally {
      setBusyId(null);
    }
  };

  const pendingCount = orders.filter((o) => o.status === "pending_approval").length;

  return (
    <Page className="p-4 md:p-6 max-w-7xl mx-auto space-y-5">
      {/* Top Bar */}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <div className="flex items-center gap-2.5">
            <h1 className="text-2xl font-black text-slate-900 dark:text-white flex items-center gap-2">
              <IconDeviceMobile size={26} stroke={iconStroke} className="text-[#59A352]" />
              Mobile Pickup & Delivery
            </h1>
            <span
              className={clsx(
                "inline-flex items-center gap-1.5 h-6 px-2.5 rounded-full text-xs font-bold",
                isSocketConnected
                  ? "bg-emerald-100 text-emerald-700 dark:bg-emerald-950/60 dark:text-emerald-400"
                  : "bg-gray-100 text-gray-500"
              )}
            >
              <span className={clsx("w-2 h-2 rounded-full", isSocketConnected ? "bg-emerald-500" : "bg-gray-400")} />
              {isSocketConnected ? "Live" : "Offline"}
            </span>
          </div>
          <p className="text-sm text-slate-500 dark:text-gray-400">
            Accept incoming customer app orders to Kitchen (KDS) and manage pickup / delivery dispatch.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <button
            type="button"
            onClick={handleTogglePause}
            className={clsx(
              "h-[44px] px-4 rounded-2xl font-bold text-sm flex items-center gap-2 active:scale-95 transition-all",
              isPaused
                ? "bg-amber-500 text-white hover:bg-amber-600"
                : "bg-gray-100 dark:bg-[#2a2a2a] text-slate-800 dark:text-white hover:bg-gray-200"
            )}
          >
            {isPaused ? <IconPlayerPlay size={18} /> : <IconPlayerPause size={18} />}
            {isPaused ? "Resume Online Orders" : "Pause Rush"}
          </button>

          <button
            type="button"
            onClick={() => mutate()}
            className="w-[44px] h-[44px] rounded-2xl bg-gray-100 dark:bg-[#2a2a2a] flex items-center justify-center hover:bg-gray-200 active:scale-95"
            title="Refresh"
          >
            <IconRefresh size={18} />
          </button>

          <Link
            to="/dashboard/settings/online-ordering"
            className="h-[44px] px-4 rounded-2xl border border-gray-200 dark:border-gray-700 bg-white dark:bg-[#252525] font-bold text-sm flex items-center gap-2 hover:bg-gray-50 active:scale-95"
          >
            <IconSettings size={18} />
            Settings
          </Link>
        </div>
      </div>

      {!isEnabled && (
        <div className="rounded-2xl border border-amber-300 bg-amber-50 dark:bg-amber-950/30 p-4 flex flex-wrap items-center justify-between gap-3">
          <div className="text-sm font-semibold text-amber-900 dark:text-amber-200">
            Mobile App Ordering is currently turned OFF for this store. Enable it in Settings to start receiving orders.
          </div>
          <Link
            to="/dashboard/settings/online-ordering"
            className="h-[42px] px-4 rounded-xl bg-amber-600 text-white text-sm font-bold flex items-center active:scale-95"
          >
            Configure Now
          </Link>
        </div>
      )}

      {/* Filter Pills */}
      <div className="flex items-center gap-2 overflow-x-auto no-scrollbar pb-1">
        {STATUS_TABS.map((tItem) => (
          <button
            key={tItem.key}
            type="button"
            onClick={() => setTab(tItem.key)}
            className={clsx(
              "h-[42px] px-4 rounded-2xl text-sm font-bold whitespace-nowrap transition-all active:scale-95 flex items-center gap-2",
              tab === tItem.key
                ? "bg-[#59A352] text-white shadow-sm"
                : "bg-white dark:bg-[#252525] border border-gray-200 dark:border-gray-700 text-slate-700 dark:text-gray-200"
            )}
          >
            {tItem.label}
            {tItem.key === "pending" && pendingCount > 0 && (
              <span className="px-2 py-0.5 text-xs rounded-full bg-amber-400 text-slate-900 font-black">
                {pendingCount}
              </span>
            )}
          </button>
        ))}
      </div>

      {/* Orders Grid */}
      {isLoading ? (
        <div className="flex h-48 items-center justify-center">
          <IconRefresh className="w-7 h-7 animate-spin text-[#59A352]" />
        </div>
      ) : orders.length === 0 ? (
        <div className="rounded-3xl border border-dashed border-gray-300 dark:border-gray-700 py-16 text-center">
          <IconDeviceMobile size={44} stroke={1.4} className="mx-auto text-gray-400" />
          <p className="mt-3 font-bold text-slate-700 dark:text-gray-200">No mobile orders in this view</p>
          <p className="text-sm text-slate-500 mt-1">
            Incoming Pickup and Delivery orders from your Flutter app appear here in real time.
          </p>
        </div>
      ) : (
        <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
          {orders.map((order) => {
            const isDelivery = order.fulfillment_type === "delivery";
            const isPending = order.status === "pending_approval";
            const isBusy = busyId === order.id;
            const addr = order.delivery_address;
            const mapsUrl =
              addr?.lat && addr?.lng ? `https://www.google.com/maps/search/?api=1&query=${addr.lat},${addr.lng}` : null;

            return (
              <div
                key={order.id}
                className={clsx(
                  "rounded-3xl border bg-white dark:bg-[#252525] p-5 flex flex-col justify-between gap-4 shadow-sm",
                  isPending
                    ? "border-amber-400 ring-2 ring-amber-400/30"
                    : "border-gray-200/80 dark:border-gray-800"
                )}
              >
                <div className="space-y-3">
                  {/* Top row */}
                  <div className="flex flex-wrap items-start justify-between gap-2">
                    <div>
                      <div className="flex items-center gap-2">
                        <span className="font-mono font-black text-base text-slate-900 dark:text-white">
                          {order.order_number}
                        </span>
                        <span
                          className={clsx(
                            "inline-flex items-center gap-1 px-2.5 py-0.5 rounded-full text-xs font-bold",
                            isDelivery
                              ? "bg-purple-100 text-purple-800 dark:bg-purple-950/60 dark:text-purple-300"
                              : "bg-sky-100 text-sky-800 dark:bg-sky-950/60 dark:text-sky-300"
                          )}
                        >
                          {isDelivery ? <IconTruckDelivery size={14} /> : <IconShoppingBag size={14} />}
                          {isDelivery ? "Delivery" : "Pickup"}
                        </span>
                      </div>
                      <div className="text-xs text-slate-500 dark:text-gray-400 mt-1 flex flex-wrap items-center gap-2">
                        <span className="font-semibold text-slate-700 dark:text-gray-200">
                          {order.customer_name || "Customer"}
                        </span>
                        <span>•</span>
                        <a href={`tel:${order.customer_phone}`} className="inline-flex items-center gap-1 hover:underline">
                          <IconPhone size={13} /> {order.customer_phone}
                        </a>
                      </div>
                    </div>

                    <div className="flex flex-col items-end gap-1">
                      <span
                        className={clsx(
                          "px-2.5 py-1 rounded-full text-xs font-bold",
                          STATUS_BADGE[order.status] || "bg-gray-100 text-gray-700"
                        )}
                      >
                        {STATUS_LABEL[order.status] || order.status}
                      </span>
                      <span
                        className={clsx(
                          "text-[11px] font-bold uppercase",
                          order.payment_status === "paid" ? "text-emerald-600" : "text-amber-600"
                        )}
                      >
                        {order.payment_status === "paid"
                          ? `PAID (${order.payment_method})`
                          : `UNPAID (${order.payment_method})`}
                      </span>
                    </div>
                  </div>

                  {/* Schedule / Timing */}
                  <div className="flex flex-wrap items-center gap-2 text-xs">
                    <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-xl bg-gray-100 dark:bg-[#1e1e1e] font-semibold">
                      <IconClock size={14} />
                      {order.schedule_type === "scheduled" && order.scheduled_for
                        ? `Scheduled: ${new Date(order.scheduled_for).toLocaleString()}`
                        : `ASAP (ETA ${order.eta_minutes || 20} min)`}
                    </span>
                    {order.approved_order_id && (
                      <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-xl bg-emerald-50 dark:bg-emerald-950/40 text-emerald-700 dark:text-emerald-300 font-semibold">
                        <IconChefHat size={14} /> POS Order #{order.approved_order_id}
                      </span>
                    )}
                  </div>

                  {/* Delivery address box */}
                  {isDelivery && addr && (
                    <div className="rounded-2xl bg-gray-50 dark:bg-[#1e1e1e] p-3 text-xs space-y-1">
                      <div className="flex items-start justify-between gap-2">
                        <div className="flex items-start gap-1.5 text-slate-800 dark:text-gray-200 font-semibold">
                          <IconMapPin size={15} className="text-rose-500 shrink-0 mt-0.5" />
                          <span>
                            {addr.label ? `[${addr.label}] ` : ""}
                            {addr.address_text}
                          </span>
                        </div>
                        {mapsUrl && (
                          <a
                            href={mapsUrl}
                            target="_blank"
                            rel="noreferrer"
                            className="inline-flex items-center gap-1 text-blue-600 font-bold shrink-0 hover:underline"
                          >
                            Map <IconExternalLink size={13} />
                          </a>
                        )}
                      </div>
                      {addr.landmark_note && (
                        <div className="text-slate-500 pl-5">Note: {addr.landmark_note}</div>
                      )}
                      {order.distance_km !== null && (
                        <div className="text-slate-500 pl-5">
                          Distance: {Number(order.distance_km).toFixed(1)} km · Fee: ${Number(order.delivery_fee || 0).toFixed(2)}
                        </div>
                      )}
                      {order.driver_name && (
                        <div className="text-purple-700 dark:text-purple-300 font-semibold pl-5">
                          Driver: {order.driver_name} {order.driver_phone ? `(${order.driver_phone})` : ""}
                        </div>
                      )}
                    </div>
                  )}

                  {/* Line Items */}
                  <div className="border-t border-b border-gray-100 dark:border-gray-800 py-2.5 space-y-1.5">
                    {(order.items || []).map((it) => (
                      <div key={it.id} className="flex items-start justify-between gap-2 text-sm">
                        <div className="min-w-0">
                          <span className="font-bold text-slate-900 dark:text-white">
                            {it.quantity}× {it.item_title}
                          </span>
                          {it.variant_title && (
                            <span className="text-xs text-slate-500 ml-1">({it.variant_title})</span>
                          )}
                          {Array.isArray(it.addons) && it.addons.length > 0 && (
                            <div className="text-xs text-slate-500">
                              + {it.addons.map((a) => a.title).join(", ")}
                            </div>
                          )}
                          {Array.isArray(it.combo) && it.combo.length > 0 && (
                            <div className="text-xs text-slate-500">
                              {it.combo.map((c) => c.title).join(", ")}
                            </div>
                          )}
                          {it.notes && <div className="text-xs italic text-amber-600">"{it.notes}"</div>}
                        </div>
                        <span className="font-semibold text-slate-700 dark:text-gray-200 shrink-0">
                          ${Number(it.line_total || 0).toFixed(2)}
                        </span>
                      </div>
                    ))}
                    {order.notes && (
                      <div className="text-xs text-amber-700 dark:text-amber-400 pt-1 font-medium">
                        Order Note: {order.notes}
                      </div>
                    )}
                  </div>

                  {/* Totals */}
                  {[
                    ["Delivery fee", Number(order.delivery_fee || 0)],
                    [order.promo_code ? `Discount (${order.promo_code})` : "Discount", -Number(order.promotion_discount || 0)],
                    [order.customer_group_name || "Group discount", -Number(order.group_discount || 0)],
                    [`Points used (${order.points_redeemed || 0})`, -Number(order.points_discount || 0)],
                  ]
                    .filter(([, amount]) => amount !== 0)
                    .map(([label, amount]) => (
                      <div key={label} className="flex items-center justify-between text-xs text-slate-500">
                        <span>{label}</span>
                        <span>
                          {amount < 0 ? "-" : ""}${Math.abs(amount).toFixed(2)}
                        </span>
                      </div>
                    ))}
                  <div className="flex items-center justify-between text-sm font-black text-slate-900 dark:text-white">
                    <span>Total</span>
                    <span>${Number(order.grand_total || 0).toFixed(2)}</span>
                  </div>
                </div>

                {/* Action Controls (>= 44px touch targets) */}
                <div className="pt-2 space-y-2">
                  {isPending && (
                    <>
                      <div className="flex items-center gap-2">
                        <span className="text-xs font-bold text-slate-500">ETA:</span>
                        {[15, 25, 35, 45].map((mins) => {
                          const active = Number(etaSelection[order.id] || order.eta_minutes || 25) === mins;
                          return (
                            <button
                              key={mins}
                              type="button"
                              onClick={() => setEtaSelection((p) => ({ ...p, [order.id]: mins }))}
                              className={clsx(
                                "h-[36px] px-3 rounded-xl text-xs font-bold active:scale-95",
                                active
                                  ? "bg-slate-900 text-white dark:bg-white dark:text-slate-900"
                                  : "bg-gray-100 dark:bg-[#1e1e1e] text-slate-700 dark:text-gray-300"
                              )}
                            >
                              {mins}m
                            </button>
                          );
                        })}
                      </div>
                      <div className="grid grid-cols-2 gap-2.5">
                        <button
                          type="button"
                          disabled={isBusy}
                          onClick={() => setRejectModal({ order, reason: "" })}
                          className="h-[48px] rounded-2xl border border-rose-200 dark:border-rose-900 text-rose-600 font-bold text-sm flex items-center justify-center gap-1.5 hover:bg-rose-50 active:scale-95 disabled:opacity-50"
                        >
                          <IconX size={18} /> Reject
                        </button>
                        <button
                          type="button"
                          disabled={isBusy}
                          onClick={() => handleApprove(order)}
                          className="h-[48px] rounded-2xl bg-[#59A352] hover:bg-[#4a8b44] text-white font-bold text-sm flex items-center justify-center gap-1.5 active:scale-95 disabled:opacity-50"
                        >
                          <IconCheck size={18} /> Accept & Send to KDS
                        </button>
                      </div>
                    </>
                  )}

                  {["confirmed", "preparing"].includes(order.status) && (
                    <div className="grid grid-cols-2 gap-2.5">
                      {order.status === "confirmed" && (
                        <button
                          type="button"
                          disabled={isBusy}
                          onClick={() => handleStatusUpdate(order, "preparing")}
                          className="h-[46px] rounded-2xl bg-indigo-600 hover:bg-indigo-700 text-white font-bold text-sm active:scale-95"
                        >
                          Mark Preparing
                        </button>
                      )}
                      <button
                        type="button"
                        disabled={isBusy}
                        onClick={() => handleStatusUpdate(order, "ready")}
                        className={clsx(
                          "h-[46px] rounded-2xl bg-emerald-600 hover:bg-emerald-700 text-white font-bold text-sm active:scale-95",
                          order.status === "preparing" && "col-span-2"
                        )}
                      >
                        Mark Ready
                      </button>
                    </div>
                  )}

                  {order.status === "ready" && (
                    <div className="grid grid-cols-1 gap-2">
                      {isDelivery ? (
                        <button
                          type="button"
                          disabled={isBusy}
                          onClick={() =>
                            setDispatchModal({
                              order,
                              driverName: order.driver_name || "",
                              driverPhone: order.driver_phone || "",
                            })
                          }
                          className="h-[48px] rounded-2xl bg-purple-600 hover:bg-purple-700 text-white font-bold text-sm flex items-center justify-center gap-2 active:scale-95"
                        >
                          <IconTruckDelivery size={18} /> Dispatch Out for Delivery
                        </button>
                      ) : (
                        <button
                          type="button"
                          disabled={isBusy}
                          onClick={() =>
                            handleStatusUpdate(order, "completed", { payment_status: "paid" })
                          }
                          className="h-[48px] rounded-2xl bg-[#59A352] hover:bg-[#4a8b44] text-white font-bold text-sm flex items-center justify-center gap-2 active:scale-95"
                        >
                          <IconCash size={18} />
                          {order.payment_status === "paid"
                            ? "Handed Over (Complete)"
                            : "Collect Cash & Complete Pickup"}
                        </button>
                      )}
                    </div>
                  )}

                  {order.status === "out_for_delivery" && (
                    <button
                      type="button"
                      disabled={isBusy}
                      onClick={() =>
                        handleStatusUpdate(order, "delivered", { payment_status: "paid" })
                      }
                      className="w-full h-[48px] rounded-2xl bg-teal-600 hover:bg-teal-700 text-white font-bold text-sm flex items-center justify-center gap-2 active:scale-95"
                    >
                      <IconCheck size={18} />
                      {order.payment_status === "paid"
                        ? "Mark Delivered"
                        : "Mark Delivered & COD Collected"}
                    </button>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {/* Dispatch Driver Modal */}
      {dispatchModal && (
        <div className="fixed inset-0 z-50 bg-black/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-[#252525] rounded-3xl max-w-md w-full p-6 space-y-4 shadow-xl">
            <h3 className="text-lg font-black text-slate-900 dark:text-white">
              Dispatch {dispatchModal.order.order_number}
            </h3>
            <p className="text-xs text-slate-500">
              Optional: enter the delivery rider's name and phone so the customer sees it in their live tracker.
            </p>
            <div className="space-y-3">
              <input
                type="text"
                placeholder="Driver Name (optional)"
                value={dispatchModal.driverName}
                onChange={(e) => setDispatchModal((p) => ({ ...p, driverName: e.target.value }))}
                className="w-full h-[46px] px-4 rounded-2xl bg-gray-50 dark:bg-[#1e1e1e] border border-gray-200 dark:border-gray-700 text-sm"
              />
              <input
                type="tel"
                placeholder="Driver Phone (optional)"
                value={dispatchModal.driverPhone}
                onChange={(e) => setDispatchModal((p) => ({ ...p, driverPhone: e.target.value }))}
                className="w-full h-[46px] px-4 rounded-2xl bg-gray-50 dark:bg-[#1e1e1e] border border-gray-200 dark:border-gray-700 text-sm"
              />
            </div>
            <div className="grid grid-cols-2 gap-2.5 pt-2">
              <button
                type="button"
                onClick={() => setDispatchModal(null)}
                className="h-[46px] rounded-2xl bg-gray-100 dark:bg-[#333] font-bold text-sm active:scale-95"
              >
                Cancel
              </button>
              <button
                type="button"
                onClick={() =>
                  handleStatusUpdate(dispatchModal.order, "out_for_delivery", {
                    driver_name: dispatchModal.driverName,
                    driver_phone: dispatchModal.driverPhone,
                  })
                }
                className="h-[46px] rounded-2xl bg-purple-600 text-white font-bold text-sm active:scale-95"
              >
                Mark Out for Delivery
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Reject Reason Modal */}
      {rejectModal && (
        <div className="fixed inset-0 z-50 bg-black/50 backdrop-blur-xs flex items-center justify-center p-4">
          <div className="bg-white dark:bg-[#252525] rounded-3xl max-w-md w-full p-6 space-y-4 shadow-xl">
            <h3 className="text-lg font-black text-slate-900 dark:text-white">
              Reject {rejectModal.order.order_number}?
            </h3>
            <div className="flex flex-wrap gap-2">
              {["Item out of stock", "Kitchen too busy", "Outside delivery area"].map((preset) => (
                <button
                  key={preset}
                  type="button"
                  onClick={() => setRejectModal((p) => ({ ...p, reason: preset }))}
                  className="h-[36px] px-3 rounded-xl bg-gray-100 dark:bg-[#1e1e1e] text-xs font-bold active:scale-95"
                >
                  {preset}
                </button>
              ))}
            </div>
            <input
              type="text"
              placeholder="Reason shown to customer..."
              value={rejectModal.reason}
              onChange={(e) => setRejectModal((p) => ({ ...p, reason: e.target.value }))}
              className="w-full h-[46px] px-4 rounded-2xl bg-gray-50 dark:bg-[#1e1e1e] border border-gray-200 dark:border-gray-700 text-sm"
            />
            <div className="grid grid-cols-2 gap-2.5 pt-2">
              <button
                type="button"
                onClick={() => setRejectModal(null)}
                className="h-[46px] rounded-2xl bg-gray-100 dark:bg-[#333] font-bold text-sm active:scale-95"
              >
                Cancel
              </button>
              <button
                type="button"
                onClick={handleConfirmReject}
                className="h-[46px] rounded-2xl bg-rose-600 text-white font-bold text-sm active:scale-95"
              >
                Confirm Reject
              </button>
            </div>
          </div>
        </div>
      )}
    </Page>
  );
}
