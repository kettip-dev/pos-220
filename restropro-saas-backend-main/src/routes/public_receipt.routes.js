const { Router } = require("express");
const { getPublicReceiptByTokenDB } = require("../services/public_receipt.service");

const router = Router();

/**
 * GET /api/v1/public/receipt/:token
 * Public, read-only digital receipt endpoint keyed by opaque random token.
 */
router.get("/receipt/:token", async (req, res) => {
  try {
    const token = String(req.params.token || "").trim();
    if (!/^[a-f0-9]{16,64}$/i.test(token)) {
      return res.status(400).json({
        success: false,
        message: "Invalid receipt token",
      });
    }

    const data = await getPublicReceiptByTokenDB(token);
    if (!data) {
      return res.status(404).json({
        success: false,
        message: "Receipt not found",
      });
    }

    return res.status(200).json({
      success: true,
      ...data,
    });
  } catch (err) {
    console.error("[PublicReceipt] Error:", err);
    return res.status(500).json({
      success: false,
      message: "Unable to load receipt",
    });
  }
});

module.exports = router;
