const fs = require("fs");
const { execFileSync } = require("child_process");
const { isPackaged, agentHome, configPath } = require("./paths");
const { log } = require("./logger");

/**
 * Agent settings: the POS server and one or more agent tokens.
 *
 * One computer can print for several restaurants (or several POS servers):
 * each token is its own agent in the POS, and this computer opens one
 * connection per token.
 *
 * config.json, single token (also what older agents and the desktop app write):
 *   { "serverUrl": "https://pos.example.com", "token": "rpa_..." }
 *
 * config.json, several tokens:
 *   {
 *     "serverUrl": "https://pos.example.com",            // default server
 *     "connections": [
 *       { "name": "Branch 1", "token": "rpa_..." },
 *       { "name": "Branch 2", "token": "rpa_...", "serverUrl": "https://pos2.example.com" }
 *     ]
 *   }
 */

const CONFIG_PATH = configPath();
const TOKEN_PATTERN = /^[A-Za-z0-9_\-]{8,200}$/;

function cleanUrl(value) {
  return String(value || "").trim().replace(/\/+$/, "");
}

/** "rpa_a,rpa_b", ["rpa_a", "rpa_b"], "rpa_a rpa_b" → ["rpa_a", "rpa_b"] */
function splitTokens(value) {
  const list = Array.isArray(value) ? value : [value];
  return list
    .filter((v) => typeof v === "string")
    .flatMap((v) => v.split(/[\s,;]+/))
    .map((t) => t.trim())
    .filter(Boolean);
}

/** Last 6 characters: the same hint the POS shows next to each agent. */
function tokenHint(token) {
  return `…${String(token || "").slice(-6)}`;
}

function readSavedConfig() {
  try {
    return JSON.parse(fs.readFileSync(CONFIG_PATH, "utf8"));
  } catch (_) {
    return {};
  }
}

/** Connections stored in a config.json object (both formats), without duplicates. */
function savedConnections(saved) {
  const list = [];
  const seen = new Set();
  const push = (c) => {
    const token = String(c?.token || "").trim();
    if (!token || seen.has(token)) return;
    seen.add(token);
    list.push({ token, name: String(c.name || "").trim(), serverUrl: cleanUrl(c.serverUrl) });
  };
  if (Array.isArray(saved.connections)) saved.connections.forEach(push);
  if (saved.token) push({ token: saved.token });
  return list;
}

/**
 * Settings from (highest first) command line, environment, config.json.
 *   --token a --token b  /  --token a,b  /  RESTRO_AGENT_TOKEN=a,b   use exactly these tokens
 *   --server URL  /  RESTRO_SERVER_URL                              default server
 * Returns { serverUrl, connections: [{ token, name, serverUrl }] } where every
 * connection has its server filled in.
 */
function resolveConfig(args = {}) {
  const saved = readSavedConfig();
  const serverUrl = cleanUrl(args.server || process.env.RESTRO_SERVER_URL || saved.serverUrl);
  const stored = savedConnections(saved);

  const given = splitTokens(args.token);
  const fromEnv = given.length ? [] : splitTokens(process.env.RESTRO_AGENT_TOKEN || "");
  const tokens = given.length ? given : fromEnv;

  let connections;
  if (tokens.length) {
    // Keep the name and server already saved for a token that is given again.
    connections = [...new Set(tokens)].map((token) => stored.find((c) => c.token === token) || { token, name: "", serverUrl: "" });
  } else {
    connections = stored;
  }
  return {
    serverUrl,
    connections: connections.map((c) => ({ ...c, serverUrl: c.serverUrl || serverUrl })),
  };
}

function validateUrl(url) {
  if (!url) return "Missing server URL.";
  if (!/^https?:\/\/[^\s/]+/i.test(url)) return `Server URL "${url}" must start with http:// or https://.`;
  return null;
}

function validateConfig(config) {
  if (!config.connections.length) return "Missing agent token.";
  for (const c of config.connections) {
    const problem = validateUrl(c.serverUrl);
    if (problem) return c.serverUrl ? problem : "Missing server URL.";
    if (!TOKEN_PATTERN.test(c.token)) return `Agent token ${tokenHint(c.token)} contains unexpected characters. Copy it again from Bong POS.`;
  }
  return null;
}

// The token is a secret: on the installed Windows agent only SYSTEM and
// Administrators may read config.json (well-known SIDs, so it works on any
// Windows language).
function restrictConfigAccess() {
  if (process.platform === "win32") {
    if (!isPackaged()) return;
    try {
      execFileSync("icacls", [CONFIG_PATH, "/inheritance:r", "/grant:r", "*S-1-5-18:F", "*S-1-5-32-544:F"], {
        windowsHide: true,
        stdio: "ignore",
      });
    } catch (err) {
      log(`Warning: could not restrict access to ${CONFIG_PATH}: ${err.message}`);
    }
    return;
  }
  // Linux / macOS: `sudo restro-print-agent --add-token ...` runs as root, but the
  // service runs as its own user. Give the file to whoever owns the agent folder.
  try {
    if (process.getuid && process.getuid() === 0) {
      const { uid, gid } = fs.statSync(agentHome());
      if (uid !== 0) fs.chownSync(CONFIG_PATH, uid, gid);
    }
    fs.chmodSync(CONFIG_PATH, 0o600);
  } catch (err) {
    log(`Warning: could not set the owner of ${CONFIG_PATH}: ${err.message}`);
  }
}

/** Save settings. A single plain token keeps the old format, so older agents and the desktop app still read it. */
function saveConfig(config) {
  const saved = readSavedConfig();
  const serverUrl = config.serverUrl;
  const connections = config.connections.map((c) => {
    const entry = {};
    if (c.name) entry.name = c.name;
    entry.token = c.token;
    if (c.serverUrl && c.serverUrl !== serverUrl) entry.serverUrl = c.serverUrl;
    return entry;
  });

  // Keep unrelated settings (toolsPort, ...).
  const next = { ...saved, serverUrl };
  delete next.token;
  delete next.connections;
  if (connections.length === 1 && Object.keys(connections[0]).length === 1) next.token = connections[0].token;
  else next.connections = connections;

  fs.mkdirSync(agentHome(), { recursive: true });
  fs.writeFileSync(CONFIG_PATH, JSON.stringify(next, null, 2), { mode: 0o600 });
  restrictConfigAccess();
  log(`Saved configuration to ${CONFIG_PATH} (${connections.length} token${connections.length === 1 ? "" : "s"})`);
}

/** Changed since `since` (ms)? Used to pick up tokens added while the agent runs. */
function configMtime() {
  try {
    return fs.statSync(CONFIG_PATH).mtimeMs;
  } catch (_) {
    return 0;
  }
}

module.exports = {
  CONFIG_PATH,
  TOKEN_PATTERN,
  cleanUrl,
  splitTokens,
  tokenHint,
  readSavedConfig,
  savedConnections,
  resolveConfig,
  validateUrl,
  validateConfig,
  saveConfig,
  configMtime,
};
