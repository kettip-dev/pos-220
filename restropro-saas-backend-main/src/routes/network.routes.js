const { Router } = require("express");
const crypto = require("crypto");
const { isLoggedIn, isAuthenticated } = require("../middlewares/auth.middleware");

/**
 * Network speed test endpoints.
 *
 * They measure the link between the restaurant's device and THIS server,
 * which is what the POS actually depends on (a generic speed test measures
 * a nearby ISP server instead). No database access, no tenant data.
 */
const router = Router();
const guard = [isLoggedIn, isAuthenticated];

const MAX_DOWNLOAD_BYTES = 25 * 1024 * 1024;
const MAX_UPLOAD_BYTES = 10 * 1024 * 1024;
// Random (incompressible) block, generated once and reused for every response.
const BLOCK = crypto.randomBytes(256 * 1024);

const noStore = (res) => {
  res.set({
    "Cache-Control": "no-store, no-cache, must-revalidate",
    Pragma: "no-cache",
    Expires: "0",
  });
};

router.get("/ping", ...guard, (req, res) => {
  noStore(res);
  res.status(204).end();
});

router.get("/download", ...guard, (req, res) => {
  const requested = parseInt(req.query.bytes, 10);
  const total = Math.min(
    Math.max(Number.isFinite(requested) ? requested : 5 * 1024 * 1024, 1024),
    MAX_DOWNLOAD_BYTES
  );

  noStore(res);
  res.set({
    "Content-Type": "application/octet-stream",
    "Content-Length": String(total),
    "Content-Encoding": "identity",
    "X-Accel-Buffering": "no",
  });

  let sent = 0;
  let closed = false;
  req.on("close", () => { closed = true; });

  const pump = () => {
    while (!closed && sent < total) {
      const chunk = BLOCK.subarray(0, Math.min(BLOCK.length, total - sent));
      sent += chunk.length;
      if (!res.write(chunk)) {
        res.once("drain", pump);
        return;
      }
    }
    if (!closed) res.end();
  };
  pump();
});

router.post("/upload", ...guard, (req, res) => {
  noStore(res);
  let received = 0;
  let aborted = false;

  req.on("data", (chunk) => {
    received += chunk.length;
    if (received > MAX_UPLOAD_BYTES && !aborted) {
      aborted = true;
      res.status(413).json({ success: false, message: "Upload test payload too large" });
      req.destroy();
    }
  });
  req.on("end", () => {
    if (!aborted) res.json({ success: true, bytes: received });
  });
});

module.exports = router;
