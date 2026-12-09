#!/usr/bin/env node
/**
 * Bong POS print agent.
 *
 * Runs on any always-on computer in the restaurant (Windows, macOS, Linux,
 * Raspberry Pi). It keeps an outbound connection to the Bong POS server and
 * prints jobs on LAN (TCP 9100) and USB / installed printers, which a cloud
 * server cannot reach directly.
 *
 * One agent can hold several tokens (for example one per restaurant or per
 * POS server); it opens one connection per token.
 *
 * Usage:
 *   node src/index.js --server https://pos.example.com --token rpa_xxx   (first run, saves config.json)
 *   node src/index.js --server https://pos.example.com --token rpa_a --token rpa_b
 *   node src/index.js                                                    (later runs)
 *   node src/index.js --list-printers
 *
 * Tokens:
 *   --add-token rpa_xxx [--server URL] [--name "Branch 2"]   add a token (keeps the others)
 *   --remove-token rpa_xxx | <last 6 characters>             remove a token
 *   --list-tokens                                            show the saved tokens (hidden)
 * A running agent picks up added and removed tokens within 15 seconds.
 *
 * Extra commands (used by the installers, also handy for support):
 *   --configure --server URL --token rpa_xxx [--token ...]   save settings (replaces the tokens) and exit
 *   --test [--server URL --token rpa_xxx]      check the server accepts every token, then exit
 *   --service                                  run in the background: log to file, wait for config
 *   --scan                                     find network printers (port 9100) on this computer's networks
 *   --check 192.168.1.50[:9100]                check a network printer is reachable
 *   --test-print <IP[:port] | printer name>    print a test page
 *   --drawer <IP[:port] | printer name>        open the cash drawer
 *   --version
 *
 * While running, the Printer Tools page is at http://localhost:17171
 * (--tools-port N to change it, --no-tools to turn it off).
 */

const os = require("os");
const { io } = require("socket.io-client");
const { parseTcpTarget, parseSpoolerName } = require("./address");
const { sendTcp } = require("./transports/tcp");
const { sendToSpooler, listInstalledPrinters, listInstalledPrinterDetails } = require("./transports/spooler");
const { logDir } = require("./paths");
const { log, enableFileLog, recentLines } = require("./logger");
const { buildTestPage, buildDrawerKick } = require("./escpos");
const { checkNetworkPrinter, scanNetwork } = require("./tools");
const { startDashboard, DEFAULT_PORT } = require("./dashboard");
const {
  CONFIG_PATH,
  TOKEN_PATTERN,
  cleanUrl,
  splitTokens,
  tokenHint,
  readSavedConfig,
  resolveConfig,
  validateUrl,
  validateConfig,
  saveConfig,
  configMtime,
} = require("./config");
const { version } = require("../package.json");

const TCP_ATTEMPTS = 2;
const PRINTER_REFRESH_MS = 5 * 60 * 1000;
const CONFIG_POLL_MS = 15 * 1000;
const TEST_TIMEOUT_MS = 15 * 1000;
// After the server closes our connection (token regenerated, or another agent
// started with the same token) wait before trying again, so two copies of the
// agent never fight over the connection in a tight loop.
const SERVER_KICK_RETRY_MS = 30 * 1000;

// Options that may be given more than once (--token a --token b).
const REPEATABLE = new Set(["token"]);

function parseArgs(argv) {
  const args = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (!arg.startsWith("--")) continue;
    const key = arg.slice(2);
    const next = argv[i + 1];
    let value = true;
    if (next && !next.startsWith("--")) {
      value = next;
      i++;
    }
    if (REPEATABLE.has(key) && typeof value === "string") args[key] = [...(args[key] || []), value];
    else args[key] = value;
  }
  return args;
}

const MISSING_CONFIG_HELP =
  "Run once with: restro-print-agent --server https://your-pos-domain --token rpa_...\n" +
  "(Create the token in Settings > Thermal Printers > Print Agents. Repeat --token for more than one.)";

// One queue per physical printer, so concurrent jobs never interleave (also
// when several tokens send to the same printer).
const printerQueues = new Map();
function enqueue(key, task) {
  const previous = printerQueues.get(key) || Promise.resolve();
  const run = previous.catch(() => {}).then(task);
  const tail = run.catch(() => {});
  printerQueues.set(key, tail);
  tail.then(() => {
    if (printerQueues.get(key) === tail) printerQueues.delete(key);
  });
  return run;
}

// Remember recently printed job ids: if the server re-sends a job because our
// acknowledgement was lost, confirm it again instead of printing a duplicate.
// Job ids are only unique per server, so the key includes the server.
const recentlyPrinted = new Set();
function rememberPrinted(key) {
  recentlyPrinted.add(key);
  if (recentlyPrinted.size > 1000) recentlyPrinted.delete(recentlyPrinted.values().next().value);
}

// Live state shown on the Printer Tools page (never includes a token).
const agentState = {
  startedAt: new Date().toISOString(),
  printed: 0,
  failed: 0,
};
const recentJobs = [];
function recordJob(entry) {
  recentJobs.unshift({ at: new Date().toISOString(), ...entry });
  if (recentJobs.length > 30) recentJobs.pop();
  if (entry.ok) agentState.printed++;
  else agentState.failed++;
}

// token -> live connection { conn, state, reportPrinters(), close() }
const liveConnections = new Map();
// Tokens configured right now: log lines carry the token only when there are several.
let configuredCount = 0;
const manyTokens = () => Math.max(configuredCount, liveConnections.size) > 1;

function connectionStates() {
  return [...liveConnections.values()].map((c) => ({ ...c.state }));
}

/**
 * Status for the Printer Tools page and the desktop app. The top-level fields
 * keep their single-token meaning: connected = at least one token connected.
 */
function statusSnapshot() {
  const connections = connectionStates();
  const connected = connections.filter((c) => c.connected);
  const servers = [...new Set(connections.map((c) => c.serverUrl))];
  const problems = connections.filter((c) => c.lastError).map((c) => (connections.length > 1 ? `${c.label}: ${c.lastError}` : c.lastError));
  return {
    ...agentState,
    version,
    hostname: os.hostname(),
    platform: process.platform,
    configured: connections.length > 0,
    connected: connected.length > 0,
    allConnected: connections.length > 0 && connected.length === connections.length,
    connectedCount: connected.length,
    serverUrl: servers.join(", "),
    connectedAt: connected.map((c) => c.connectedAt).sort()[0] || null,
    lastError: problems.join(" · ") || null,
    connections,
  };
}

/**
 * Print a test page (or open the cash drawer) on a USB/installed printer or a
 * network printer. Goes through the same per-printer queue and address checks
 * as real POS jobs. Never throws: returns { ok, ms } or { ok: false, error }.
 */
async function runTestPrint(target, kind = "page") {
  const isUsb = target?.type === "usb";
  const address = String((isUsb ? target?.name : target?.address) || "").trim();
  const printerLabel = isUsb ? address : address.includes(":") ? address : `${address}:9100`;
  const label = kind === "drawer" ? "Cash drawer test" : "Test page";
  const buffer = kind === "drawer" ? buildDrawerKick() : buildTestPage({ printerLabel, hostname: os.hostname(), version });
  const started = Date.now();
  try {
    if (!address) throw new Error(isUsb ? "Choose a printer." : "Enter the printer's IP address.");
    await printJob({ printer: { transport: isUsb ? "usb" : "tcp", address }, payload: buffer.toString("base64") });
    const ms = Date.now() - started;
    log(`${label} sent to ${printerLabel} (${ms} ms)`);
    recordJob({ label, printer: printerLabel, ok: true });
    return { ok: true, ms };
  } catch (err) {
    log(`${label} FAILED on ${printerLabel}: ${err.message}`);
    recordJob({ label, printer: printerLabel, ok: false, error: err.message });
    return { ok: false, error: err.message };
  }
}

/** "192.168.1.50", "192.168.1.50:9100" → network printer; anything else → installed printer name. */
function parseCliTarget(value) {
  const text = String(value || "").trim();
  return /^\d{1,3}(\.\d{1,3}){3}(:\d+)?$/.test(text) ? { type: "tcp", address: text } : { type: "usb", name: text };
}

// Network printers found by the last LAN scan. Sent to the server so the POS
// settings can offer them as choices instead of asking for an IP address.
const NETWORK_RESCAN_MS = 15 * 60 * 1000;
const networkScan = { printers: [], scannedAt: null, inFlight: null };

/** Scan the LAN (one scan at a time) and remember the result. */
function scanNetworkShared() {
  if (!networkScan.inFlight) {
    networkScan.inFlight = scanNetwork()
      .then((result) => {
        networkScan.printers = result.found.map(({ address, ms }) => ({ address, ms }));
        networkScan.scannedAt = new Date().toISOString();
        for (const live of liveConnections.values()) live.reportPrinters();
        return result;
      })
      .finally(() => (networkScan.inFlight = null));
  }
  return networkScan.inFlight;
}

function rescanIfStale() {
  const age = networkScan.scannedAt ? Date.now() - Date.parse(networkScan.scannedAt) : Infinity;
  if (age >= NETWORK_RESCAN_MS) scanNetworkShared().catch((err) => log(`Network scan failed: ${err.message}`));
}

function startPrinterTools(args) {
  if (args["no-tools"]) return;
  const saved = readSavedConfig();
  startDashboard({
    port: Number(args["tools-port"] || process.env.RESTRO_TOOLS_PORT || saved.toolsPort) || DEFAULT_PORT,
    getStatus: statusSnapshot,
    listPrinters: listInstalledPrinterDetails,
    testPrint: runTestPrint,
    checkPrinter: checkNetworkPrinter,
    scan: scanNetworkShared,
    recentJobs: () => recentJobs,
    recentLog: () => recentLines(150),
  });
}

async function printJob(job) {
  const printer = job?.printer || {};
  const buffer = Buffer.from(String(job?.payload || ""), "base64");
  if (buffer.length === 0) throw new Error("Empty print job.");

  if (printer.transport === "usb") {
    const name = parseSpoolerName(printer.address);
    return enqueue(`usb:${name}`, () => sendToSpooler(name, buffer));
  }

  const { host, port } = parseTcpTarget(printer.address);
  return enqueue(`tcp:${host}:${port}`, async () => {
    let lastError;
    for (let attempt = 1; attempt <= TCP_ATTEMPTS; attempt++) {
      try {
        return await sendTcp(host, port, buffer);
      } catch (err) {
        lastError = err;
        if (attempt < TCP_ATTEMPTS) await new Promise((r) => setTimeout(r, 500));
      }
    }
    throw lastError;
  });
}

function openSocket(conn, extra = {}) {
  return io(`${conn.serverUrl}/print-agent`, {
    auth: { token: conn.token, hostname: os.hostname(), version },
    transports: ["websocket", "polling"],
    ...extra,
  });
}

/** "Branch 2 (…a1b2c3)" or "…a1b2c3": how a token appears in logs and on the tools page. */
function connectionLabel(conn) {
  return conn.name ? `${conn.name} (${tokenHint(conn.token)})` : tokenHint(conn.token);
}

/**
 * Connect once to check the URL and token, without taking part in printing.
 * Resolves { code, message }: 0 = connected, 2 = token rejected, 1 = anything else.
 */
function testConnection(conn) {
  return new Promise((resolve) => {
    const socket = openSocket(conn, { reconnection: false, timeout: TEST_TIMEOUT_MS });
    const finish = (code, message) => {
      clearTimeout(timer);
      socket.close();
      resolve({ code, message });
    };
    const timer = setTimeout(
      () => finish(1, `no answer from ${conn.serverUrl} within ${TEST_TIMEOUT_MS / 1000}s. Check the address and this computer's internet connection.`),
      TEST_TIMEOUT_MS
    );
    socket.on("connect", () => finish(0, `connected to ${conn.serverUrl}. The token was accepted.`));
    socket.on("connect_error", (err) => {
      if (err.message === "invalid_token" || err.message === "missing_token") {
        finish(2, "the server rejected this agent token. Create or regenerate it in Settings > Thermal Printers > Print Agents.");
      } else {
        finish(1, `could not connect to ${conn.serverUrl} (${err.message}).`);
      }
    });
  });
}

/**
 * Test every token. Prints one line per token, and a last line that starts
 * with "OK:" or "FAILED:" (the desktop app and installers read it).
 * Returns the exit code: 0 all accepted, 2 a token was rejected, 1 otherwise.
 */
async function testConnections(config) {
  const results = await Promise.all(config.connections.map((conn) => testConnection(conn).then((r) => ({ conn, ...r }))));
  if (results.length === 1) {
    const r = results[0];
    console.log(`${r.code === 0 ? "OK" : "FAILED"}: ${r.message}`);
    return r.code;
  }
  for (const r of results) console.log(`  ${r.code === 0 ? "OK    " : "FAILED"}  ${connectionLabel(r.conn)}: ${r.message}`);
  const failed = results.filter((r) => r.code !== 0);
  console.log(failed.length ? `FAILED: ${failed.length} of ${results.length} tokens did not connect.` : `OK: all ${results.length} tokens were accepted.`);
  if (!failed.length) return 0;
  return failed.some((r) => r.code === 2) ? 2 : 1;
}

/** Open the long-lived connection for one token. Returns a handle with close(). */
function startConnection(conn) {
  const label = connectionLabel(conn);
  const prefix = () => (manyTokens() ? `[${label}] ` : "");
  const state = {
    label,
    name: conn.name || "",
    tokenHint: tokenHint(conn.token),
    serverUrl: conn.serverUrl,
    connected: false,
    connectedAt: null,
    lastError: null,
    printed: 0,
    failed: 0,
  };
  let closed = false;
  const timers = new Set();
  const later = (fn, ms) => {
    const t = setTimeout(() => {
      timers.delete(t);
      if (!closed) fn();
    }, ms);
    timers.add(t);
  };

  log(`${prefix()}Bong POS print agent v${version} connecting to ${conn.serverUrl} with token ${tokenHint(conn.token)}`);
  const socket = openSocket(conn, {
    reconnection: true,
    reconnectionDelay: 2000,
    reconnectionDelayMax: 30000,
  });

  const reportPrinters = async () => {
    if (closed || !socket.connected) return;
    socket.emit("agent_info", {
      printers: await listInstalledPrinters(),
      platform: process.platform,
      network_printers: networkScan.printers,
      network_scanned_at: networkScan.scannedAt,
    });
  };

  socket.on("connect", () => {
    log(`${prefix()}Connected. Waiting for print jobs...`);
    state.connected = true;
    state.connectedAt = new Date().toISOString();
    state.lastError = null;
    reportPrinters();
    rescanIfStale();
  });

  // "Scan again" in the POS printer settings.
  socket.on("scan_network", async (_payload, ack) => {
    const reply = typeof ack === "function" ? ack : typeof _payload === "function" ? _payload : () => {};
    try {
      const result = await scanNetworkShared();
      log(`${prefix()}Network scan from POS: ${result.found.length} printer(s) on ${result.subnets.map((s) => s.cidr).join(", ") || "no network"}`);
      reply({ ok: true, found: networkScan.printers, scanned_at: networkScan.scannedAt, subnets: result.subnets.map((s) => s.cidr) });
    } catch (err) {
      reply({ ok: false, error: err.message });
    }
  });

  socket.on("disconnect", (reason) => {
    state.connected = false;
    state.connectedAt = null;
    if (closed) return;
    state.lastError = `Disconnected (${reason})`;
    // A server-side disconnect does not reconnect on its own.
    if (reason === "io server disconnect") {
      log(
        `${prefix()}The server closed this connection (token regenerated, or another agent started with the same token). ` +
          `Reconnecting in ${SERVER_KICK_RETRY_MS / 1000}s.`
      );
      later(() => socket.connect(), SERVER_KICK_RETRY_MS);
    } else {
      log(`${prefix()}Disconnected (${reason}). Reconnecting...`);
    }
  });

  socket.on("connect_error", (err) => {
    if (closed) return;
    state.connected = false;
    const rejected = err.message === "invalid_token" || err.message === "missing_token";
    state.lastError = rejected ? "The server rejected the agent token." : err.message;
    // Errors raised by the server's auth middleware stop automatic reconnection.
    if (rejected) {
      log(`${prefix()}The agent token was rejected. Create a new token in Settings > Thermal Printers > Print Agents. Retrying in 60s.`);
      later(() => socket.connect(), 60000);
    } else if (!socket.active) {
      log(`${prefix()}Connection refused: ${err.message}. Retrying in 10s.`);
      later(() => socket.connect(), 10000);
    } else {
      log(`${prefix()}Connection error: ${err.message}`);
    }
  });

  socket.on("print_job", async (job, ack) => {
    const reply = typeof ack === "function" ? ack : () => {};
    const jobLabel = `job #${job?.jobId} (${job?.jobType || "raw"}) → ${job?.printer?.name || "?"} [${job?.printer?.address || "?"}]`;
    const jobEntry = {
      label: `#${job?.jobId} ${job?.jobType || "print"}`,
      printer: job?.printer?.name || job?.printer?.address || "?",
      ...(manyTokens() ? { source: label } : {}),
    };
    const dedupeKey = `${conn.serverUrl}#${job?.jobId}`;

    if (recentlyPrinted.has(dedupeKey)) {
      log(`${prefix()}Already printed ${jobLabel}; confirming again.`);
      return reply({ ok: true });
    }

    try {
      await printJob(job);
      rememberPrinted(dedupeKey);
      state.printed++;
      log(`${prefix()}Printed ${jobLabel}`);
      recordJob({ ...jobEntry, ok: true });
      reply({ ok: true });
    } catch (err) {
      state.failed++;
      log(`${prefix()}FAILED ${jobLabel}: ${err.message}`);
      recordJob({ ...jobEntry, ok: false, error: err.message });
      reply({ ok: false, error: err.message });
    }
  });

  return {
    conn,
    state,
    reportPrinters,
    close() {
      closed = true;
      for (const t of timers) clearTimeout(t);
      timers.clear();
      socket.removeAllListeners();
      socket.close();
      state.connected = false;
      log(`${prefix()}Stopped the connection for token ${tokenHint(conn.token)}.`);
    },
  };
}

/** Make the open connections match the configured tokens (adds, removes, server changes). */
function applyConnections(connections) {
  configuredCount = connections.length;
  const wanted = new Map(connections.map((c) => [c.token, c]));
  for (const [token, live] of liveConnections) {
    const next = wanted.get(token);
    if (!next || next.serverUrl !== live.conn.serverUrl || next.name !== live.conn.name) {
      live.close();
      liveConnections.delete(token);
    }
  }
  for (const conn of connections) {
    if (!liveConnections.has(conn.token)) liveConnections.set(conn.token, startConnection(conn));
  }
}

/**
 * Run the agent and keep it in step with config.json, so tokens added or
 * removed with --add-token / --remove-token (or a new installer run) apply
 * without a restart. With `waitForConfig`, a missing config is not an error.
 */
function runAgent(args, { waitForConfig = false } = {}) {
  let lastMtime = -1;
  let warned = false;

  const reload = () => {
    const mtime = configMtime();
    if (mtime === lastMtime) return;
    lastMtime = mtime;
    const config = resolveConfig(args);
    const problem = validateConfig(config);
    if (problem) {
      if (!waitForConfig && liveConnections.size === 0) {
        console.error(`${problem}\n${MISSING_CONFIG_HELP}`);
        process.exit(1);
      }
      if (!warned) {
        log(`${problem} Waiting for ${CONFIG_PATH} (checking every ${CONFIG_POLL_MS / 1000}s).`);
        warned = true;
      }
      return; // keep any connections that are already running
    }
    warned = false;
    const before = liveConnections.size;
    applyConnections(config.connections);
    if (before && liveConnections.size !== before) log(`Now printing for ${liveConnections.size} token(s).`);
  };

  reload();
  setInterval(reload, CONFIG_POLL_MS).unref();
  // Keeps the process alive while waiting for a config.
  setInterval(() => {
    for (const live of liveConnections.values()) live.reportPrinters();
  }, PRINTER_REFRESH_MS);
  setInterval(() => [...liveConnections.values()].some((l) => l.state.connected) && rescanIfStale(), PRINTER_REFRESH_MS).unref();
}

/** Find a saved token by its full value or its last characters (as the POS shows it). */
function findToken(connections, value) {
  const text = String(value || "").trim().replace(/^…/, "");
  if (!text) return [];
  const exact = connections.filter((c) => c.token === text);
  if (exact.length) return exact;
  return text.length >= 4 ? connections.filter((c) => c.token.endsWith(text)) : [];
}

function printTokenList(config) {
  if (!config.connections.length) {
    console.log(`No tokens saved in ${CONFIG_PATH}.`);
    return;
  }
  console.log(`${config.connections.length} token(s) in ${CONFIG_PATH}:`);
  for (const c of config.connections) console.log(`  ${connectionLabel(c)}  →  ${c.serverUrl || "(no server)"}`);
}

/** --add-token / --remove-token / --list-tokens. Returns an exit code. */
function manageTokens(args) {
  const current = resolveConfig({});
  if (args["list-tokens"]) {
    printTokenList(current);
    return 0;
  }

  if (args["add-token"]) {
    const tokens = splitTokens(args["add-token"]);
    const bad = tokens.find((t) => !TOKEN_PATTERN.test(t));
    if (!tokens.length || bad) {
      console.error("The token is missing or contains unexpected characters. Copy it again from Bong POS.");
      return 1;
    }
    const serverUrl = cleanUrl(args.server) || current.serverUrl;
    const problem = validateUrl(serverUrl);
    if (problem) {
      console.error(`${problem} Add --server https://your-pos-domain.`);
      return 1;
    }
    const name = typeof args.name === "string" ? args.name.trim() : "";
    const connections = current.connections.filter((c) => !tokens.includes(c.token));
    for (const token of tokens) connections.push({ token, name: tokens.length === 1 ? name : "", serverUrl });
    // The first server stays the default; a token for another server keeps its own.
    saveConfig({ serverUrl: current.serverUrl || serverUrl, connections });
    printTokenList(resolveConfig({}));
    return 0;
  }

  const matches = findToken(current.connections, args["remove-token"]);
  if (matches.length !== 1) {
    console.error(
      matches.length ? "More than one token matches. Give more characters of the token." : `No saved token matches "${args["remove-token"]}".`
    );
    printTokenList(current);
    return 1;
  }
  saveConfig({ serverUrl: current.serverUrl, connections: current.connections.filter((c) => c !== matches[0]) });
  console.log(`Removed ${connectionLabel(matches[0])}.`);
  printTokenList(resolveConfig({}));
  return 0;
}

async function main() {
  const args = parseArgs(process.argv.slice(2));

  if (args.version) {
    console.log(version);
    return;
  }

  if (args["list-printers"]) {
    const printers = await listInstalledPrinterDetails();
    if (!printers.length) console.log("No installed printers found.");
    for (const p of printers) {
      const notes = [p.virtual && "virtual: cannot print receipts", p.offline && "offline"].filter(Boolean);
      console.log(`${p.name}${notes.length ? `  (${notes.join(", ")})` : ""}`);
    }
    return;
  }

  if (args.scan) {
    const r = await scanNetwork();
    console.log(`Scanned ${r.scanned} addresses on ${r.subnets.map((s) => s.cidr).join(", ") || "no private network"}.`);
    console.log(r.found.length ? r.found.map((f) => `  ${f.address}  (${f.ms} ms)`).join("\n") : "No printers found on port 9100.");
    return;
  }

  if (args.check) {
    const r = await checkNetworkPrinter(String(args.check));
    console.log(r.ok ? `OK: ${r.address} is reachable (${r.ms} ms).` : `FAILED: ${r.error}`);
    process.exitCode = r.ok ? 0 : 1;
    return;
  }

  if (args["test-print"] || args.drawer) {
    const r = await runTestPrint(parseCliTarget(args["test-print"] || args.drawer), args.drawer ? "drawer" : "page");
    console.log(r.ok ? `OK: sent in ${r.ms} ms. Check the printer.` : `FAILED: ${r.error}`);
    process.exitCode = r.ok ? 0 : 1;
    return;
  }

  if (args["add-token"] || args["remove-token"] || args["list-tokens"]) {
    process.exitCode = manageTokens(args);
    return;
  }

  if (args.test) {
    const config = resolveConfig(args);
    const problem = validateConfig(config);
    if (problem) {
      console.log(`FAILED: ${problem}`);
      process.exitCode = 1;
      return;
    }
    process.exitCode = await testConnections(config);
    return;
  }

  if (args.configure) {
    const config = resolveConfig(args);
    const problem = validateConfig(config);
    if (problem) {
      console.error(`${problem}\n${MISSING_CONFIG_HELP}`);
      process.exitCode = 1;
      return;
    }
    saveConfig(config);
    return;
  }

  if (args.service) {
    // Background mode (Windows scheduled task, Linux systemd): no console,
    // never exit for a missing config, so the agent starts by itself once it
    // is configured.
    enableFileLog(logDir());
    process.on("uncaughtException", (err) => log("Unexpected error:", err));
    process.on("unhandledRejection", (err) => log("Unexpected error:", err));
    startPrinterTools(args);
    runAgent(args, { waitForConfig: true });
    return;
  }

  const config = resolveConfig(args);
  const problem = validateConfig(config);
  if (problem) {
    console.error(`${problem}\n${MISSING_CONFIG_HELP}`);
    process.exit(1);
  }
  // Remember CLI-provided settings so the agent can restart without arguments.
  // From then on config.json is the source, so --add-token applies while it runs.
  let runArgs = args;
  if (args.server || args.token) {
    saveConfig(config);
    runArgs = { ...args, server: undefined, token: undefined };
  }
  startPrinterTools(args);
  runAgent(runArgs);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
