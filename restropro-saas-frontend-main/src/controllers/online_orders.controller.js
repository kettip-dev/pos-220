import useSWR from "swr";
import ApiClient from "../helpers/ApiClient";

const fetcher = (url) => ApiClient.get(url).then((res) => res.data);

export function useOnlineOrderingSettings() {
  const { data, error, isLoading, mutate } = useSWR("/online-orders/settings", fetcher);
  return {
    settings: data?.settings || null,
    storeCode: data?.storeCode || "",
    storeName: data?.storeName || "",
    error,
    isLoading,
    mutate,
  };
}

export function useOnlineOrders({ status = "active", refreshInterval = 15000 } = {}) {
  const url = `/online-orders?status=${encodeURIComponent(status)}`;
  const { data, error, isLoading, mutate } = useSWR(url, fetcher, {
    refreshInterval,
    revalidateOnFocus: true,
  });
  return {
    orders: Array.isArray(data?.orders) ? data.orders : [],
    isEnabled: Boolean(data?.is_enabled),
    isPaused: Boolean(data?.is_paused),
    pauseReason: data?.pause_reason || "",
    error,
    isLoading,
    mutate,
  };
}

export const saveOnlineOrderingSettings = (payload) =>
  ApiClient.post("/online-orders/settings", payload);

export const uploadMobileBanner = (file) => {
  const body = new FormData();
  body.append("image", file);
  return ApiClient.post("/online-orders/banner-image", body);
};

export const toggleOnlineOrderingPause = (is_paused, pause_reason = "") =>
  ApiClient.post("/online-orders/pause", { is_paused, pause_reason });

export const approveOnlineOrder = (id, eta_minutes) =>
  ApiClient.post(`/online-orders/${id}/approve`, { eta_minutes });

export const rejectOnlineOrder = (id, reason) =>
  ApiClient.post(`/online-orders/${id}/reject`, { reason });

export const updateOnlineOrderStatus = (id, payload) =>
  ApiClient.patch(`/online-orders/${id}/status`, payload);
