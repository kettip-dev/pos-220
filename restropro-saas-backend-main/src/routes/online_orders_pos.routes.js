const { Router } = require("express");
const {
  isLoggedIn,
  isAuthenticated,
  authorize,
  isSubscriptionActive,
} = require("../middlewares/auth.middleware");
const { requiresSingleBusiness } = require("../middlewares/data_scope.middleware");
const { SCOPES } = require("../config/user.config");
const {
  getSettings,
  updateSettings,
  togglePause,
  uploadBanner,
  listPosOnlineOrders,
  approveOrder,
  rejectOrder,
  updateStatus,
} = require("../controllers/online_orders_pos.controller");

const router = Router();

const base = [isLoggedIn, isAuthenticated, isSubscriptionActive];
const settingsReadGuard = [...base, authorize([SCOPES.SETTINGS, SCOPES.POS, SCOPES.ORDERS]), requiresSingleBusiness];
const settingsWriteGuard = [...base, authorize([SCOPES.SETTINGS]), requiresSingleBusiness];
const posOpsGuard = [...base, authorize([SCOPES.POS, SCOPES.ORDERS, SCOPES.UPDATE_ORDER]), requiresSingleBusiness];

router.get("/settings", ...settingsReadGuard, getSettings);
router.post("/settings", ...settingsWriteGuard, updateSettings);
router.post("/banner-image", ...settingsWriteGuard, uploadBanner);
router.post("/pause", ...posOpsGuard, togglePause);

router.get("/", ...posOpsGuard, listPosOnlineOrders);
router.post("/:id/approve", ...posOpsGuard, approveOrder);
router.post("/:id/reject", ...posOpsGuard, rejectOrder);
router.patch("/:id/status", ...posOpsGuard, updateStatus);

module.exports = router;
