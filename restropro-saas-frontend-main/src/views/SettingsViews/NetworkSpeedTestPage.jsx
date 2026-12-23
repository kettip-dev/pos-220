import React, { useMemo, useRef, useState } from "react";
import {
  IconArrowDown,
  IconArrowUp,
  IconBolt,
  IconCircleCheck,
  IconAlertTriangle,
  IconCircleX,
  IconMinus,
  IconPlus,
  IconPlayerPlay,
  IconWifi,
} from "@tabler/icons-react";
import { useTranslation } from "react-i18next";
import Page from "../../components/Page";
import { iconStroke } from "../../config/config";
import { API } from "../../config/config";

/*
 * Internet requirements for POS AllKh.
 *
 * The POS sends small JSON requests (orders, payments) and keeps one live
 * Socket.IO connection per device for KDS / waiter sync. Menu photos are the
 * heaviest traffic. Latency matters more than raw speed: a slow ping makes
 * every tap on "Send to kitchen" or "Pay" feel slow.
 */
const BASE = {
  minimum: { down: 2, up: 1, ping: 300 },
  recommended: { down: 10, up: 3, ping: 100 },
};
// Extra bandwidth per device (POS, KDS screen, waiter tablet, QR menu guests).
const PER_DEVICE = { minimum: { down: 0.5, up: 0.25 }, recommended: { down: 1.5, up: 0.5 } };

const requirementFor = (level, devices) => {
  const extra = Math.max(devices - 1, 0);
  return {
    down: +(BASE[level].down + PER_DEVICE[level].down * extra).toFixed(1),
    up: +(BASE[level].up + PER_DEVICE[level].up * extra).toFixed(1),
    ping: BASE[level].ping,
  };
};

const TEST_SECONDS = 6;
const PARALLEL = 3;

const url = (path) => `${API}/network/${path}${path.includes("?") ? "&" : "?"}_=${Date.now()}${Math.random()}`;
const median = (arr) => {
  const s = [...arr].sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
};
const toMbps = (bytes, ms) => (bytes * 8) / (ms / 1000) / 1e6;

async function measurePing(samples = 10) {
  const times = [];
  for (let i = 0; i < samples; i++) {
    const t0 = performance.now();
    const res = await fetch(url("ping"), { credentials: "include", cache: "no-store" });
    if (res.status === 401) throw new Error("auth");
    times.push(performance.now() - t0);
  }
  times.shift(); // first request pays for DNS / TLS / connection setup
  const jitter =
    times.slice(1).reduce((sum, t, i) => sum + Math.abs(t - times[i]), 0) / Math.max(times.length - 1, 1);
  return { ping: median(times), jitter };
}

async function measureDownload(onProgress) {
  let bytes = 0;
  const start = performance.now();
  const deadline = start + TEST_SECONDS * 1000;
  const controller = new AbortController();

  const worker = async () => {
    while (performance.now() < deadline) {
      const res = await fetch(url(`download?bytes=${8 * 1024 * 1024}`), {
        credentials: "include",
        cache: "no-store",
        signal: controller.signal,
      });
      if (!res.ok || !res.body) throw new Error("download");
      const reader = res.body.getReader();
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        bytes += value.length;
        onProgress(toMbps(bytes, performance.now() - start));
        if (performance.now() >= deadline) {
          controller.abort();
          return;
        }
      }
    }
  };

  await Promise.all(Array.from({ length: PARALLEL }, () => worker().catch((e) => {
    if (e.name !== "AbortError") throw e;
  })));
  return toMbps(bytes, performance.now() - start);
}

function uploadOnce(blob, onChunk, signal) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    let last = 0;
    xhr.open("POST", url("upload"));
    xhr.withCredentials = true;
    xhr.setRequestHeader("Content-Type", "application/octet-stream");
    xhr.upload.onprogress = (e) => {
      onChunk(e.loaded - last);
      last = e.loaded;
    };
    xhr.onload = () => (xhr.status < 400 ? resolve() : reject(new Error("upload")));
    xhr.onerror = () => reject(new Error("upload"));
    xhr.onabort = () => resolve();
    signal.addEventListener("abort", () => xhr.abort());
    xhr.send(blob);
  });
}

async function measureUpload(onProgress) {
  const data = new Uint8Array(2 * 1024 * 1024);
  // crypto.getRandomValues is limited to 64KB per call
  for (let i = 0; i < data.length; i += 65536) crypto.getRandomValues(data.subarray(i, i + 65536));
  const blob = new Blob([data], { type: "application/octet-stream" });

  let bytes = 0;
  const start = performance.now();
  const deadline = start + TEST_SECONDS * 1000;
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), TEST_SECONDS * 1000 + 50);

  const worker = async () => {
    while (performance.now() < deadline && !controller.signal.aborted) {
      await uploadOnce(blob, (n) => {
        bytes += n;
        onProgress(toMbps(bytes, performance.now() - start));
      }, controller.signal);
    }
  };
  try {
    await Promise.all(Array.from({ length: PARALLEL }, worker));
  } finally {
    clearTimeout(timer);
  }
  return toMbps(bytes, performance.now() - start);
}

function Metric({ icon, label, value, unit, active }) {
  return (
    <div
      className={`rounded-3xl border p-5 bg-white dark:bg-[#252525] transition-colors ${
        active ? "border-[#59A352]" : "border-gray-200/80 dark:border-gray-800"
      }`}
    >
      <div className="flex items-center gap-2 text-slate-500 dark:text-gray-400 text-sm font-medium">
        {icon}
        {label}
      </div>
      <div className="mt-2 flex items-baseline gap-1.5">
        <span className={`text-4xl font-bold tabular-nums text-restro-green-dark dark:text-white ${active ? "animate-pulse" : ""}`}>
          {value ?? "–"}
        </span>
        <span className="text-sm text-slate-400">{unit}</span>
      </div>
    </div>
  );
}

export default function NetworkSpeedTestPage() {
  const { t } = useTranslation();
  const [devices, setDevices] = useState(3);
  const [phase, setPhase] = useState("idle"); // idle | ping | download | upload | done | error
  const [result, setResult] = useState({});
  const [error, setError] = useState("");
  const running = useRef(false);

  const minimum = useMemo(() => requirementFor("minimum", devices), [devices]);
  const recommended = useMemo(() => requirementFor("recommended", devices), [devices]);

  const runTest = async () => {
    if (running.current) return;
    running.current = true;
    setError("");
    setResult({});
    try {
      setPhase("ping");
      const { ping, jitter } = await measurePing();
      setResult((r) => ({ ...r, ping, jitter }));

      setPhase("download");
      const down = await measureDownload((v) => setResult((r) => ({ ...r, down: v })));
      setResult((r) => ({ ...r, down }));

      setPhase("upload");
      const up = await measureUpload((v) => setResult((r) => ({ ...r, up: v })));
      setResult((r) => ({ ...r, up }));

      setPhase("done");
    } catch (e) {
      setPhase("error");
      setError(
        e.message === "auth"
          ? t("speed_test.error_auth", "Your session expired. Please sign in again and retry.")
          : t("speed_test.error_failed", "The test could not reach the POS AllKh server. Check that this device is online and try again.")
      );
    } finally {
      running.current = false;
    }
  };

  const verdict = useMemo(() => {
    if (phase !== "done") return null;
    const { down, up, ping } = result;
    const meets = (req) => down >= req.down && up >= req.up && ping <= req.ping;
    if (meets(recommended)) return "great";
    if (meets(minimum)) return "ok";
    return "slow";
  }, [phase, result, minimum, recommended]);

  const fmt = (v, digits = 1) => (v == null ? null : v.toFixed(digits));
  const isRunning = ["ping", "download", "upload"].includes(phase);

  const verdictUi = {
    great: {
      cls: "border-emerald-300 bg-emerald-50 text-emerald-800 dark:bg-emerald-900/20 dark:border-emerald-800 dark:text-emerald-300",
      icon: <IconCircleCheck stroke={iconStroke} className="w-7 h-7 shrink-0" />,
      title: t("speed_test.verdict_great", "Great: your internet is ready for POS AllKh"),
      body: t("speed_test.verdict_great_desc", "Orders, payments, kitchen screens and printing will feel instant with {{devices}} devices.", { devices }),
    },
    ok: {
      cls: "border-amber-300 bg-amber-50 text-amber-800 dark:bg-amber-900/20 dark:border-amber-800 dark:text-amber-300",
      icon: <IconAlertTriangle stroke={iconStroke} className="w-7 h-7 shrink-0" />,
      title: t("speed_test.verdict_ok", "Usable, but below recommended"),
      body: t("speed_test.verdict_ok_desc", "The POS will work, but it can feel slow at rush hour. Consider a faster plan or a wired connection for the main POS."),
    },
    slow: {
      cls: "border-red-300 bg-red-50 text-red-800 dark:bg-red-900/20 dark:border-red-800 dark:text-red-300",
      icon: <IconCircleX stroke={iconStroke} className="w-7 h-7 shrink-0" />,
      title: t("speed_test.verdict_slow", "Too slow for reliable service"),
      body: t("speed_test.verdict_slow_desc", "Expect delays sending orders and taking payments. Upgrade your internet plan, move closer to the Wi-Fi router, or use a 4G backup."),
    },
  };

  const cell = (value, req, lowerIsBetter = false) => {
    if (value == null) return "";
    const ok = lowerIsBetter ? value <= req : value >= req;
    return ok ? "text-emerald-600 dark:text-emerald-400" : "text-red-500";
  };

  return (
    <Page className="p-4 md:p-8 max-w-5xl mx-auto space-y-6">
      {/* Header */}
      <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
        <div className="flex items-center gap-3">
          <div className="w-12 h-12 rounded-2xl flex items-center justify-center bg-gray-100 dark:bg-[#333] text-[#59A352] shrink-0">
            <IconWifi stroke={iconStroke} className="w-6 h-6" />
          </div>
          <div>
            <h3 className="font-bold text-xl text-restro-green-dark dark:text-white leading-tight">
              {t("speed_test.title", "Internet Speed Test")}
            </h3>
            <p className="text-xs text-slate-500 dark:text-gray-400 mt-1">
              {t("speed_test.subtitle", "Measures the connection between this device and the POS AllKh server.")}
            </p>
          </div>
        </div>
        <button
          type="button"
          onClick={runTest}
          disabled={isRunning}
          className="min-h-[48px] px-6 rounded-2xl bg-[#59A352] hover:bg-[#4c8e46] text-white font-semibold flex items-center justify-center gap-2 active:scale-95 transition-all disabled:opacity-60"
        >
          {isRunning ? (
            <IconBolt stroke={iconStroke} className="w-5 h-5 animate-pulse" />
          ) : (
            <IconPlayerPlay stroke={iconStroke} className="w-5 h-5" />
          )}
          {isRunning
            ? t(`speed_test.phase_${phase}`, { ping: "Testing ping...", download: "Testing download...", upload: "Testing upload..." }[phase])
            : phase === "idle"
            ? t("speed_test.start", "Start Test")
            : t("speed_test.retest", "Test Again")}
        </button>
      </div>

      {/* Live metrics */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <Metric
          icon={<IconArrowDown stroke={iconStroke} className="w-4 h-4" />}
          label={t("speed_test.download", "Download")}
          value={fmt(result.down)}
          unit="Mbps"
          active={phase === "download"}
        />
        <Metric
          icon={<IconArrowUp stroke={iconStroke} className="w-4 h-4" />}
          label={t("speed_test.upload", "Upload")}
          value={fmt(result.up)}
          unit="Mbps"
          active={phase === "upload"}
        />
        <Metric
          icon={<IconBolt stroke={iconStroke} className="w-4 h-4" />}
          label={t("speed_test.ping", "Ping")}
          value={fmt(result.ping, 0)}
          unit="ms"
          active={phase === "ping"}
        />
        <Metric
          icon={<IconWifi stroke={iconStroke} className="w-4 h-4" />}
          label={t("speed_test.jitter", "Jitter")}
          value={fmt(result.jitter, 0)}
          unit="ms"
          active={phase === "ping"}
        />
      </div>

      {verdict && (
        <div className={`rounded-3xl border p-5 flex items-start gap-3 ${verdictUi[verdict].cls}`}>
          {verdictUi[verdict].icon}
          <div>
            <p className="font-bold">{verdictUi[verdict].title}</p>
            <p className="text-sm mt-1 opacity-90">{verdictUi[verdict].body}</p>
          </div>
        </div>
      )}

      {phase === "error" && (
        <div className="rounded-3xl border border-red-300 bg-red-50 text-red-700 dark:bg-red-900/20 dark:border-red-800 dark:text-red-300 p-5 text-sm">
          {error}
        </div>
      )}

      {/* Requirements */}
      <div className="rounded-3xl border border-gray-200/80 dark:border-gray-800 bg-white dark:bg-[#252525] p-6 space-y-5">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <div>
            <h4 className="font-bold text-lg text-restro-green-dark dark:text-white">
              {t("speed_test.requirements_title", "Internet needed for POS AllKh")}
            </h4>
            <p className="text-xs text-slate-500 dark:text-gray-400 mt-1">
              {t("speed_test.requirements_desc", "Count every device that uses the system at the same time: POS terminals, kitchen screens, waiter phones and tablets.")}
            </p>
          </div>
          <div className="flex items-center gap-2 shrink-0">
            <button
              type="button"
              onClick={() => setDevices((d) => Math.max(1, d - 1))}
              className="w-[42px] h-[42px] rounded-xl border border-gray-200 dark:border-gray-700 flex items-center justify-center active:scale-95 transition"
              aria-label={t("speed_test.fewer_devices", "Fewer devices")}
            >
              <IconMinus stroke={iconStroke} className="w-5 h-5" />
            </button>
            <div className="min-w-[96px] text-center">
              <div className="text-2xl font-bold tabular-nums text-restro-green-dark dark:text-white">{devices}</div>
              <div className="text-[11px] text-slate-400">{t("speed_test.devices", "devices")}</div>
            </div>
            <button
              type="button"
              onClick={() => setDevices((d) => Math.min(30, d + 1))}
              className="w-[42px] h-[42px] rounded-xl border border-gray-200 dark:border-gray-700 flex items-center justify-center active:scale-95 transition"
              aria-label={t("speed_test.more_devices", "More devices")}
            >
              <IconPlus stroke={iconStroke} className="w-5 h-5" />
            </button>
          </div>
        </div>

        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="text-left text-slate-500 dark:text-gray-400 border-b border-gray-200 dark:border-gray-800">
                <th className="py-2 pr-4 font-medium"></th>
                <th className="py-2 pr-4 font-medium">{t("speed_test.download", "Download")}</th>
                <th className="py-2 pr-4 font-medium">{t("speed_test.upload", "Upload")}</th>
                <th className="py-2 font-medium">{t("speed_test.ping", "Ping")}</th>
              </tr>
            </thead>
            <tbody className="text-restro-green-dark dark:text-white">
              <tr className="border-b border-gray-100 dark:border-gray-800">
                <td className="py-3 pr-4 font-semibold">{t("speed_test.minimum", "Minimum")}</td>
                <td className="py-3 pr-4 tabular-nums">{minimum.down} Mbps</td>
                <td className="py-3 pr-4 tabular-nums">{minimum.up} Mbps</td>
                <td className="py-3 tabular-nums">&lt; {minimum.ping} ms</td>
              </tr>
              <tr className="border-b border-gray-100 dark:border-gray-800">
                <td className="py-3 pr-4 font-semibold text-[#59A352]">{t("speed_test.recommended", "Recommended")}</td>
                <td className="py-3 pr-4 tabular-nums">{recommended.down} Mbps</td>
                <td className="py-3 pr-4 tabular-nums">{recommended.up} Mbps</td>
                <td className="py-3 tabular-nums">&lt; {recommended.ping} ms</td>
              </tr>
              {phase === "done" && (
                <tr>
                  <td className="py-3 pr-4 font-semibold">{t("speed_test.your_result", "Your result")}</td>
                  <td className={`py-3 pr-4 tabular-nums font-semibold ${cell(result.down, recommended.down)}`}>{fmt(result.down)} Mbps</td>
                  <td className={`py-3 pr-4 tabular-nums font-semibold ${cell(result.up, recommended.up)}`}>{fmt(result.up)} Mbps</td>
                  <td className={`py-3 tabular-nums font-semibold ${cell(result.ping, recommended.ping, true)}`}>{fmt(result.ping, 0)} ms</td>
                </tr>
              )}
            </tbody>
          </table>
        </div>

        <ul className="text-xs text-slate-500 dark:text-gray-400 space-y-1.5 list-disc pl-4 leading-relaxed">
          <li>{t("speed_test.tip_ping", "Ping matters more than speed: under 100 ms makes sending orders and taking payments feel instant.")}</li>
          <li>{t("speed_test.tip_wired", "Plug the main POS into the router with a LAN cable when you can. Wi-Fi far from the router is the most common cause of slowness.")}</li>
          <li>{t("speed_test.tip_guest", "Keep guest Wi-Fi on a separate network so customers streaming video do not slow down the POS.")}</li>
          <li>{t("speed_test.tip_backup", "Keep a 4G hotspot as backup. If the internet drops, the POS queues orders on the device and sends them when you are back online.")}</li>
          <li>{t("speed_test.tip_rush", "Run this test at your busiest time of day for the most realistic result.")}</li>
        </ul>
      </div>
    </Page>
  );
}
