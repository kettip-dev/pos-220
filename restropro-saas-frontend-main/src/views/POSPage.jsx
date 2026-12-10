import React, { useContext, useEffect, useRef, useState } from 'react'
import { useTranslation } from 'react-i18next';
import Page from "../components/Page";
import DeleteModal from "../components/DeleteModal";
import { IconPlus, IconNotes, IconArmchair, IconScreenShare, IconSearch, IconDeviceFloppy, IconChefHat, IconCash, IconMinus, IconNote, IconTrash, IconFilter, IconPhoto, IconFilterFilled, IconClipboardList, IconX, IconClearAll, IconPencil, IconCheck, IconCarrot, IconRotate, IconQrcode, IconArmchair2, IconUser, IconUsers, IconCategory, IconGridDots, IconLayoutGrid, IconListDetails, IconListTree, IconMenu4, IconLayoutGridFilled, IconMenu2, IconLayoutList, IconLayout2, IconLayout2Filled, IconAlertTriangleFilled, IconChevronUp, IconShoppingCart, IconCopy, IconReceipt, IconLayersIntersect, IconLoader2, IconTag, IconSparkles, IconFlame, IconBan, IconGift, IconDiscount2, IconPencilPlus, IconHistory, IconBulb, IconCloudOff, IconCloudUpload, IconStarFilled, IconStar, IconChevronDown } from "@tabler/icons-react";
import { VITE_BACKEND_SOCKET_IO, iconStroke } from "../config/config";
import { approveQROrder, cancelAllQROrders, cancelQROrder, createOrder, createOrderAndInvoice, getDrafts, getQROrders, getQROrdersCount, initPOS, setDrafts, getUpsellPairs, getCustomerLastOrder, getPosFavorites, savePosFavorites } from "../controllers/pos.controller";
import { CURRENCIES } from '../config/currencies.config';
import { PAYMENT_ICONS } from "../config/payment_icons";
import { toast } from "react-hot-toast";
import { searchCustomer } from '../controllers/customers.controller';
import { Link, useNavigate, useLocation, useOutletContext } from 'react-router-dom';
import { setDetailsForReceiptPrint, triggerPrintReceipt, triggerPrintToken, getDetailsForReceiptPrint } from '../helpers/ReceiptHelper';
import { SocketContext } from "../contexts/SocketContext";
import { initSocket } from '../utils/socket';
import { getImageURL, setImageStorageConfig } from '../helpers/ImageHelper';
import { getUserDetailsInLocalStorage } from '../helpers/UserDetails';
import AsyncCreatableSelect from 'react-select/async-creatable';
import DialogAddCustomer from '../components/DialogAddCustomer';
import POSMenuItemDetailedView from '../components/POSMenuItemDetailedView';
import POSMenuItemCompactView from '../components/POSMenuItemCompactView';
import TablePickerModal from '../components/tables/TablePickerModal';
import POSOrderHeader from '../components/pos/POSOrderHeader';
import POSModifierDrawer from '../components/pos/POSModifierDrawer';
import MenuLanguageSwitcher from '../components/pos/MenuLanguageSwitcher';
import { useMenuLanguage, setMenuLanguageSettings, registerMenuTranslations } from '../helpers/MenuLanguageHelper';
import POSPaymentDrawer from '../components/pos/POSPaymentDrawer';
import POSDraftsDrawer from '../components/pos/POSDraftsDrawer';
import POSCustomerDrawer from '../components/pos/POSCustomerDrawer';
import POSQROrdersDrawer from '../components/pos/POSQROrdersDrawer';
import POSPaymentSuccessModal from '../components/pos/POSPaymentSuccessModal';
import POSPromotionDrawer from '../components/pos/POSPromotionDrawer';
import POSSplitBillDrawer from '../components/pos/POSSplitBillDrawer';
import POSSoldOutDrawer from '../components/pos/POSSoldOutDrawer';
import POSLineAdjustDrawer, { reasonLabel } from '../components/pos/POSLineAdjustDrawer';
import POSOpenItemModal from '../components/pos/POSOpenItemModal';
import POSComboDrawer from '../components/pos/POSComboDrawer';
import POSGiftCardDrawer from '../components/pos/POSGiftCardDrawer';
import POSOfflineQueueDrawer from '../components/pos/POSOfflineQueueDrawer';
import { newClientOrderId, isNetworkError, enqueueOrder, getQueue, subscribeQueue, flushQueue, removeFromQueue, retryQueued, saveInitCache, loadInitCache } from '../helpers/OfflineOrderQueue';
import { useKitchenStations } from '../controllers/kitchen_stations.controller';
import { useActivePromotions } from '../controllers/promotions.controller';
import { 
  evaluateCartPromotions, 
  calculateCustomerGroupDiscount, 
  combineCartDiscounts 
} from '../helpers/promotionEvaluator';
import { clsx } from "clsx";
import { mutate } from "swr";
import { useTheme } from '../contexts/ThemeContext';
import ManagerPinModal from '../components/common/ManagerPinModal';
import { checkMyShiftEligibility } from '../controllers/shift_roster.controller';
import { useRegisterStatus, isRegisterClosedError } from '../controllers/register.controller';
import RegisterPanel from '../components/register/RegisterPanel';
import OpenRegisterModal from '../components/register/OpenRegisterModal';
import { useTicketSide, TICKET_SIDES, useDisplayPrefs } from '../helpers/POSLayoutPrefs';
import { CATEGORY_ALL_TONE, CATEGORY_FAVORITES_TONE, toneForIndex } from '../helpers/CategoryTones';
import RoomPickerModal from '../components/pos/RoomPickerModal';
import DeliveryAppPickerModal from '../components/pos/DeliveryAppPickerModal';
import { useDeliveryPlatforms, applyMarkup, platformLabel } from '../controllers/delivery_platform.controller';
import { getPmsSettings } from '../controllers/pms.controller';


export default function POSPage() {
  const { t } = useTranslation();
  const { displayName, displayOrderItem } = useMenuLanguage();
  const outletCtx = useOutletContext() || {};
  const isNavCollapsed = outletCtx.isOperationalBarCollapsed || false;
  const onToggleNav = outletCtx.toggleOperationalBar || null;

  const [posDeleteModalConfig, setPosDeleteModalConfig] = useState(null);
  const user = getUserDetailsInLocalStorage();
  const { socket, isSocketConnected } = useContext(SocketContext);
  const navigate = useNavigate();
  const location = useLocation();
  const { theme } = useTheme();
  const diningOptionRef = useRef();
  const tableRef = useRef();
  const [isTablePickerOpen, setIsTablePickerOpen] = useState(false);
  const [selectedTableTitle, setSelectedTableTitle] = useState("");
  const [isDraftsDrawerOpen, setIsDraftsDrawerOpen] = useState(false);
  const [isCustomerDrawerOpen, setIsCustomerDrawerOpen] = useState(false);
  const [isQrOrdersDrawerOpen, setIsQrOrdersDrawerOpen] = useState(false);
  const [isPromotionDrawerOpen, setIsPromotionDrawerOpen] = useState(false);
  const [isSplitDrawerOpen, setIsSplitDrawerOpen] = useState(false);
  const [soldOutDrawer, setSoldOutDrawer] = useState({ open: false, itemId: null });
  const [adjustLineIndex, setAdjustLineIndex] = useState(null);
  // Hold & fire: new lines join the active course; later courses wait for "Fire".
  const [activeCourse, setActiveCourse] = useState(1);
  const [holdLaterCourses, setHoldLaterCourses] = useState(true);
  const [seatPickerIndex, setSeatPickerIndex] = useState(null);
  // Tap a ticket line to select it; its actions open under it (one line at a time).
  const [selectedLineIndex, setSelectedLineIndex] = useState(null);
  const [isOpenItemOpen, setIsOpenItemOpen] = useState(false);
  const [comboItem, setComboItem] = useState(null);
  const [upsellPairs, setUpsellPairs] = useState({});
  const [dismissedSuggestions, setDismissedSuggestions] = useState([]);
  const [isRepeatingOrder, setIsRepeatingOrder] = useState(false);
  const [isGiftCardOpen, setIsGiftCardOpen] = useState(false);
  // Offline: orders kept on this device until the server is reachable again.
  const [offlineQueue, setOfflineQueue] = useState(() => getQueue(getUserDetailsInLocalStorage()?.tenant_id));
  const [isOnline, setIsOnline] = useState(() => (typeof navigator === 'undefined' ? true : navigator.onLine !== false));
  const [isSyncingQueue, setIsSyncingQueue] = useState(false);
  const [isQueueDrawerOpen, setIsQueueDrawerOpen] = useState(false);
  const { data: kitchenStationsList = [] } = useKitchenStations();
  const [splitBillOrder, setSplitBillOrder] = useState(null);

  // Cash register session for this device
  const { data: registerStatus, mutate: mutateRegisterStatus } = useRegisterStatus();
  const [isRegisterPanelOpen, setIsRegisterPanelOpen] = useState(false);
  const [isOpenRegisterModalOpen, setIsOpenRegisterModalOpen] = useState(false);
  const hasPromptedRegisterRef = useRef(false);
  const registerSession = registerStatus?.boundSession || null;
  const isRegisterEnforced = Number(registerStatus?.settings?.enforce_session) === 1;

  useEffect(() => {
    if (!socket) return;
    const handleRegisterUpdate = () => mutateRegisterStatus();
    socket.on("register_update", handleRegisterUpdate);
    return () => socket.off("register_update", handleRegisterUpdate);
  }, [socket, mutateRegisterStatus]);

  // 86 board: merge availability changes pushed by any terminal / QR order.
  const applyAvailabilityChanges = (items) => {
    if (!items) {
      setState((prev) => ({
        ...prev,
        menuItems: (prev.menuItems || []).map((m) => ({ ...m, is_sold_out: 0, stock_limit: null })),
      }));
      return;
    }
    const byId = new Map(items.map((i) => [String(i.id), i]));
    setState((prev) => ({
      ...prev,
      menuItems: (prev.menuItems || []).map((m) => {
        const change = byId.get(String(m.id));
        return change ? { ...m, ...change } : m;
      }),
    }));
  };

  useEffect(() => {
    if (!socket) return;
    const handleAvailability = (payload) => {
      if (payload?.reset) applyAvailabilityChanges(null);
      else if (Array.isArray(payload?.items)) applyAvailabilityChanges(payload.items);
    };
    socket.on("menu_availability_update", handleAvailability);
    return () => socket.off("menu_availability_update", handleAvailability);
  }, [socket]);

  // Ask once per visit to open a register when payments require one.
  useEffect(() => {
    if (!registerStatus || hasPromptedRegisterRef.current) return;
    hasPromptedRegisterRef.current = true;
    if (isRegisterEnforced && !registerSession) setIsOpenRegisterModalOpen(true);
  }, [registerStatus, isRegisterEnforced, registerSession]);

  // "Register" tab on the left rail navigates here with state.openRegister
  useEffect(() => {
    if (!location.state?.openRegister || !registerStatus) return;
    if (registerSession) setIsRegisterPanelOpen(true);
    else setIsOpenRegisterModalOpen(true);
    const { openRegister, ...restState } = location.state;
    navigate(location.pathname, { replace: true, state: restState });
  }, [location.state, registerStatus, registerSession]);

  // Shift Heartbeat & Warning Banner
  const [shiftExpiredAlert, setShiftExpiredAlert] = useState(false);
  const [isShiftOverridden, setIsShiftOverridden] = useState(false);
  const [showShiftOverrideModal, setShowShiftOverrideModal] = useState(false);

  useEffect(() => {
    if (user?.role === "admin" || user?.role === "group_owner" || user?.role === "superadmin") {
      return;
    }

    const checkShift = async () => {
      if (isShiftOverridden) return;
      try {
        const res = await checkMyShiftEligibility();
        if (res.data?.success && !res.data.allowed) {
          setShiftExpiredAlert(true);
        } else {
          setShiftExpiredAlert(false);
        }
      } catch (err) {
        console.error("Shift check error:", err);
      }
    };

    checkShift();
    const interval = setInterval(checkShift, 5 * 60 * 1000);
    return () => clearInterval(interval);
  }, [user, isShiftOverridden]);
  const [enteredCouponCode, setEnteredCouponCode] = useState("");
  const { promotions: activePromotionsList = [] } = useActivePromotions();
  const [completedPaymentInfo, setCompletedPaymentInfo] = useState(null);
  const isQrOrdersDrawerOpenRef = useRef(false);

  useEffect(() => {
    isQrOrdersDrawerOpenRef.current = isQrOrdersDrawerOpen;
  }, [isQrOrdersDrawerOpen]);

  // dialog: notes ref
  const dialogNotesIndexRef = useRef();
  const dialogNotesTextRef = useRef();
  // dialog: notes ref

  // dialog: category filter
  const categoryFilterDropdownRef = useRef(null);
  // dialog: category filter

  // dialog: category filter
  const draftTitleRef = useRef(null);
  // dialog: category filter

  // dialog: search customer
  const searchCustomerRef = useRef(null);
  // dialog: search customer

  const tapSound = new Audio("/tap.mp3");

  const [state, setState] = useState({
    view:"compact",
    categories: [],
    menuItems: [],
    paymentTypes: [],
    printSettings: null,
    storeSettings: null,
    storeTables: [],
    serviceCharge:null,
    currency: "",
    isLoading: true,

    cartItems: [],
    customerType: "WALKIN",
    customer: null,
    addCustomerDefaultValue: null,

    searchQuery: "",
    selectedCategory: "all",

    selectedItemId: null,

    drafts: [],

    itemsTotal: 0,
    discountType: "fixed",
    discountValue: 0,
    discountAmount: 0,
    taxTotal: 0,
    serviceChargeTotal:0,
    payableTotal: 0,

    orderId: null,
    tokenNo: null,

    qrOrdersCount: 0,
    qrOrders: [],
    selectedQrOrderItem: null,

    selectedPaymentType: null,
  });

  const [isMobileCartOpen, setIsMobileCartOpen] = useState(false);
  const [isCategorySheetOpen, setIsCategorySheetOpen] = useState(false); // phone category picker
  const [isMobileSearchOpen, setIsMobileSearchOpen] = useState(false);
  const [isPaySummaryExpanded, setIsPaySummaryExpanded] = useState(false);
  const [dualScreenRoomId, setDualScreenRoomId] = useState(null);
  const [dualScreenUrl, setDualScreenUrl] = useState(null);
  const [newCounterInput, setNewCounterInput] = useState('');
  const [selectedDiningOption, setSelectedDiningOption] = useState('dinein');
  const [tenderedAmount, setTenderedAmount] = useState('');
  const [isDiscountDrawerOpen, setIsDiscountDrawerOpen] = useState(false);
  const [activeTableContext, setActiveTableContext] = useState(null);

  // New Drawer, Tablet, and Cashier UX states
  const [isPaymentDrawerOpen, setIsPaymentDrawerOpen] = useState(false);
  const [isModifierDrawerOpen, setIsModifierDrawerOpen] = useState(false);
  const [activeCustomizingItem, setActiveCustomizingItem] = useState(null);
  const [guestCount, setGuestCount] = useState(1);
  // Hotel room service: the checked-in guest this order goes to (null = none)
  const [roomService, setRoomService] = useState(null);
  const [isRoomPickerOpen, setIsRoomPickerOpen] = useState(false);
  // Delivery-app order (Grab, Foodpanda, ...): { id, name, color, markup, paymentTypeId, ref }
  const [deliveryApp, setDeliveryApp] = useState(null);
  const [isAppPickerOpen, setIsAppPickerOpen] = useState(false);
  const { data: deliveryPlatforms } = useDeliveryPlatforms({ activeOnly: true });
  const [isRoomServiceEnabled, setIsRoomServiceEnabled] = useState(false);
  const [editingNoteIndex, setEditingNoteIndex] = useState(null);
  const [inlineNoteText, setInlineNoteText] = useState('');
  const [isSubmittingPayment, setIsSubmittingPayment] = useState(false);
  const [isSendingToKitchen, setIsSendingToKitchen] = useState(false);
  const [customExchangeRate, setCustomExchangeRate] = useState(null);
  const searchInputRef = useRef(null); // catalog-bar search (tablet/desktop, "/" shortcut)
  const mobileSearchInputRef = useRef(null); // header search (phones)

  // Per-terminal layout: which side the order ticket sits on (Settings > POS Layout)
  const [ticketSide] = useTicketSide();
  const isTicketLeft = ticketSide === TICKET_SIDES.LEFT;
  // Per-terminal menu tile display (Settings > POS Layout)
  const [displayPrefs] = useDisplayPrefs();

  // 'Add to Same Line' preference (persisted in localStorage, default true)
  const [isAddSameLine, setIsAddSameLine] = useState(() => {
    const stored = localStorage.getItem("restro_pos_add_to_same_line");
    return stored === null ? true : stored === "true";
  });

  const toggleAddSameLine = () => {
    const nextVal = !isAddSameLine;
    setIsAddSameLine(nextVal);
    localStorage.setItem("restro_pos_add_to_same_line", String(nextVal));
    playTapSound();
    if (nextVal) {
      toast.success(t('pos.same_line_enabled', 'Add to same line: ON (combines identical items)'));
    } else {
      toast(t('pos.same_line_disabled', 'Add to same line: OFF (separate lines)'));
    }
  };

  // Helper to check if two cart items are identical (same item, variant, addons, notes)
  const areItemsIdentical = (itemA, itemB) => {
    if (!itemA || !itemB) return false;

    // 1. Menu item ID
    const idA = itemA.id ?? itemA.item_id;
    const idB = itemB.id ?? itemB.item_id;
    if (idA !== idB) return false;

    // 2. Variant
    const varA = itemA.variant?.id ?? itemA.variant_id ?? null;
    const varB = itemB.variant?.id ?? itemB.variant_id ?? null;
    if (String(varA || '') !== String(varB || '')) return false;

    // 3. Addons
    const getNormalizedAddons = (item) => {
      const list = item.addons || item.addons_ids || [];
      if (!Array.isArray(list)) return '';
      return list
        .map(a => (typeof a === 'object' && a !== null) ? a.id : a)
        .filter(Boolean)
        .map(Number)
        .sort((a, b) => a - b)
        .join(',');
    };
    if (getNormalizedAddons(itemA) !== getNormalizedAddons(itemB)) return false;

    // 3a. Combos: same choices only
    const comboKey = (it) => (it.combo?.options || []).map(Number).sort((a, b) => a - b).join(',');
    if (comboKey(itemA) !== comboKey(itemB)) return false;

    // 3b. Open items: different name or price = different line
    if ((itemA.custom_title || null) !== (itemB.custom_title || null)) return false;
    if (itemA.custom_title && Number(itemA.price) !== Number(itemB.price)) return false;

    // 4. Different course or seat = different line
    if (Number(itemA.course || 1) !== Number(itemB.course || 1)) return false;
    if (Number(itemA.seat || 0) !== Number(itemB.seat || 0)) return false;

    // 4b. Comped / discounted lines carry a single-use approval: never merge them
    if (itemA.adjust?.type || itemB.adjust?.type) return false;

    // 5. Notes: items with different custom notes should stay on separate lines
    const noteA = (itemA.notes || '').trim();
    const noteB = (itemB.notes || '').trim();
    if (noteA !== noteB) return false;

    return true;
  };

  const { categories, menuItems, paymentTypes, printSettings, storeSettings, storeTables, currency, cartItems, searchQuery, selectedCategory, selectedItemId, drafts, customer, customerType, isLoading } = state;


  const posBillingMode = storeSettings?.pos_payment_mode || storeSettings?.posPaymentMode || "flexible";
  const isPrepaidOnly = posBillingMode === "prepaid";
  const isPostpaidOnly = posBillingMode === "postpaid";
  const isKitchenEnabled = storeSettings?.is_kitchen_enabled !== 0 && storeSettings?.is_kitchen_enabled !== false && storeSettings?.isKitchenEnabled !== false;
  // Courses are opt-in per terminal (Settings → POS Layout).
  const coursesEnabled = isKitchenEnabled && displayPrefs.useCourses;
  const currentCourse = coursesEnabled ? activeCourse : 1;

  // Check if cart has duplicate identical lines that can be merged
  const hasDuplicateLines = React.useMemo(() => {
    if (!cartItems || cartItems.length < 2) return false;
    for (let i = 0; i < cartItems.length; i++) {
      for (let j = i + 1; j < cartItems.length; j++) {
        if (areItemsIdentical(cartItems[i], cartItems[j])) return true;
      }
    }
    return false;
  }, [cartItems]);

  // Consolidate duplicate identical lines into single lines with summed quantity
  const handleConsolidateCartLines = () => {
    if (!cartItems || cartItems.length < 2) return;
    const merged = [];
    cartItems.forEach(item => {
      const existingIndex = merged.findIndex(m => areItemsIdentical(m, item));
      if (existingIndex !== -1) {
        merged[existingIndex] = {
          ...merged[existingIndex],
          quantity: (Number(merged[existingIndex].quantity) || 1) + (Number(item.quantity) || 1)
        };
      } else {
        merged.push({ ...item });
      }
    });
    setState(prev => ({
      ...prev,
      cartItems: merged
    }));
    playTapSound();
    toast.success(t('pos.lines_consolidated', 'Duplicate lines consolidated into same lines'));
  };

  const categoryCounts = React.useMemo(() => {
    const counts = { all: 0 };
    (menuItems || []).forEach(item => {
      if (item.is_enabled) {
        counts.all = (counts.all || 0) + 1;
        if (item.category_id) {
          counts[item.category_id] = (counts[item.category_id] || 0) + 1;
        }
      }
    });
    return counts;
  }, [menuItems]);

  // Per-cashier favourites: saved on the server per user, so they follow the cashier to any terminal.
  const [favoriteIds, setFavoriteIds] = useState([]);
  const [isFavoriteEditMode, setIsFavoriteEditMode] = useState(false);
  const favoriteIdSet = React.useMemo(() => new Set(favoriteIds), [favoriteIds]);
  const favoriteSaveSeq = useRef(0);

  useEffect(() => {
    let cancelled = false;
    getPosFavorites()
      .then((res) => {
        if (!cancelled && Array.isArray(res?.data?.menuItemIds)) setFavoriteIds(res.data.menuItemIds);
      })
      .catch((err) => console.error('Failed to load POS favorites', err));
    return () => { cancelled = true; };
  }, []);

  const toggleFavorite = async (menuItemId) => {
    const previous = favoriteIds;
    const next = previous.includes(menuItemId)
      ? previous.filter((id) => id !== menuItemId)
      : [...previous, menuItemId];
    setFavoriteIds(next);
    playTapSound();
    const seq = ++favoriteSaveSeq.current;
    try {
      await savePosFavorites(next);
    } catch (err) {
      console.error(err);
      if (seq === favoriteSaveSeq.current) setFavoriteIds(previous);
      toast.error(t('pos.favorites_save_failed', 'Could not save favorites. Try again.'));
    }
  };

  // Keep the selected category visible in the vertical rail (only scrolls the rail itself)
  const categoryRailRef = useRef(null);
  useEffect(() => {
    const rail = categoryRailRef.current;
    const btn = rail?.querySelector(`[data-category-id="${selectedCategory}"]`);
    if (!rail || !btn) return;
    const top = btn.offsetTop - rail.offsetTop;
    if (top < rail.scrollTop || top + btn.offsetHeight > rail.scrollTop + rail.clientHeight) {
      rail.scrollTo({ top: top - 8, behavior: 'smooth' });
    }
  }, [selectedCategory]);

  // A fresh ticket starts at course 1.
  useEffect(() => {
    if (!cartItems || cartItems.length === 0) {
      setActiveCourse(1);
      setSeatPickerIndex(null);
      setSelectedLineIndex(null);
      setDismissedSuggestions([]);
    }
  }, [cartItems?.length]);

  // Up to four items often ordered with what is on the ticket
  // (catalog bar shows all four; the phone cart strip shows the first two).
  const pairSuggestions = React.useMemo(() => {
    if (!cartItems || cartItems.length === 0) return [];
    const inCart = new Set(cartItems.map((c) => String(c.id)));
    const score = new Map();
    cartItems.forEach((c) => {
      (upsellPairs[c.id] || []).forEach((p) => {
        if (inCart.has(String(p.id)) || dismissedSuggestions.includes(String(p.id))) return;
        score.set(String(p.id), (score.get(String(p.id)) || 0) + Number(p.count || 1));
      });
    });
    return [...score.entries()]
      .sort((a, b) => b[1] - a[1])
      .map(([id]) => (menuItems || []).find((m) => String(m.id) === id))
      .filter((m) => m && m.is_enabled && Number(m.is_sold_out) !== 1 && Number(m.is_combo) !== 1)
      .slice(0, 4);
  }, [cartItems, upsellPairs, dismissedSuggestions, menuItems]);

  // Name of the most recently added ticket item that has pairings, shown as
  // "Often with <item>" so the cashier knows why these are suggested.
  const pairAnchorName = React.useMemo(() => {
    if (!cartItems || cartItems.length === 0) return '';
    for (let i = cartItems.length - 1; i >= 0; i -= 1) {
      const c = cartItems[i];
      if ((upsellPairs[c.id] || []).length > 0) return displayOrderItem(c)?.title || c.title || '';
    }
    return '';
  }, [cartItems, upsellPairs, displayOrderItem]);

  const addSuggestedItem = (m) =>
    (m.variants?.length || m.addons?.length ? btnOpenVariantAndAddonModal(m.id) : addItemToCart(m));
  const dismissSuggestion = (m) => setDismissedSuggestions((prev) => [...prev, String(m.id)]);

  const soldOutCount = React.useMemo(
    () => (menuItems || []).filter((m) => m.is_enabled && Number(m.is_sold_out) === 1).length,
    [menuItems]
  );

  const handleMinusItemByMenuId = (menuItemId) => {
    const index = cartItems.findIndex(c => c.id === menuItemId && !c.variant && (!c.addons || c.addons.length === 0));
    if (index !== -1) {
      minusCartItemQuantity(index, cartItems[index].quantity);
    }
  };

  const btnClearCart = () => {
    if (!cartItems || cartItems.length === 0) return;
    setState(prev => ({
      ...prev,
      cartItems: [],
      selectedQrOrderItem: null,
      discountValue: 0,
      discountAmount: 0,
    }));
    playTapSound();
    toast.success(t('pos.cart_cleared', 'Cart cleared'));
  };

  const handleSelectDiningOption = (option) => {
    if (option === 'roomservice') {
      if (!roomService) setIsRoomPickerOpen(true);
    } else if (roomService) {
      setRoomService(null);
    }
    if (option === 'deliveryapp') {
      if (!deliveryApp) setIsAppPickerOpen(true);
    } else if (deliveryApp) {
      setDeliveryApp(null);
    }
    setSelectedDiningOption(option);
    if (diningOptionRef.current) {
      diningOptionRef.current.value = option;
    }
    broadcastOrderMeta(undefined, option, tableRef.current?.value);
  };

  useEffect(()=>{
    _initPOS();
    _initSocket();
    // "Often ordered together" pairs (cached server-side for an hour).
    getUpsellPairs().then((res) => setUpsellPairs(res?.data?.pairs || {})).catch(() => {});
    // Room Service only shows when the hotel PMS integration is on.
    getPmsSettings().then((s) => setIsRoomServiceEnabled(Boolean(Number(s?.is_enabled)))).catch(() => {});
  },[]);

  // Offline queue: track connection, mirror the queue, send when back online.
  const syncOfflineQueue = async () => {
    const tenantId = getUserDetailsInLocalStorage()?.tenant_id;
    if (!getQueue(tenantId).some((e) => e.status === 'pending')) return;
    setIsSyncingQueue(true);
    try {
      const { sent, failed } = await flushQueue(
        { order: createOrder, order_invoice: createOrderAndInvoice },
        { tenantId }
      );
      if (sent > 0) {
        toast.success(t('pos_ops.offline_sent', '{{count}} offline order(s) sent', { count: sent }));
        _initPOS();
      }
      if (failed > 0) {
        toast.error(t('pos_ops.offline_failed', '{{count}} offline order(s) need attention', { count: failed }));
        setIsQueueDrawerOpen(true);
      }
    } finally {
      setIsSyncingQueue(false);
    }
  };

  useEffect(() => {
    const tenantId = getUserDetailsInLocalStorage()?.tenant_id;
    const unsubscribe = subscribeQueue(() => setOfflineQueue(getQueue(tenantId)));
    const goOnline = () => {
      setIsOnline(true);
      syncOfflineQueue();
    };
    const goOffline = () => setIsOnline(false);
    window.addEventListener('online', goOnline);
    window.addEventListener('offline', goOffline);
    syncOfflineQueue();
    const timer = setInterval(() => {
      if (navigator.onLine !== false) syncOfflineQueue();
    }, 30000);
    return () => {
      unsubscribe();
      window.removeEventListener('online', goOnline);
      window.removeEventListener('offline', goOffline);
      clearInterval(timer);
    };
  }, []);

  useEffect(() => {
    if (location.state?.selectedTableId && tableRef.current && state.storeTables?.length > 0) {
      tableRef.current.value = location.state.selectedTableId;
      const delType = location.state?.deliveryType || "dinein";
      setSelectedDiningOption(delType);
      if (diningOptionRef.current) {
        diningOptionRef.current.value = delType;
      }
      const tblObj = state.storeTables.find(t => String(t.id) === String(location.state.selectedTableId));
      if (tblObj) {
        setSelectedTableTitle(`${tblObj.table_title} (${tblObj.seating_capacity} ${t('pos.person')}) - ${tblObj.floor}`);
      }
      if (location.state?.activeTokenNo) {
        setActiveTableContext({
          tableTitle: tblObj?.table_title || location.state?.selectedTableTitle || "Table",
          tokenNo: location.state.activeTokenNo,
          orderId: location.state.activeOrderId,
        });
      }
      broadcastOrderMeta(undefined, delType, location.state.selectedTableId);
    }
  }, [location.state, state.storeTables]);

  // "Start order" on the Customers page opens POS with state.attachCustomer
  useEffect(() => {
    const attachCustomer = location.state?.attachCustomer;
    if (!attachCustomer || state.isLoading) return;
    setCustomer(attachCustomer);
    toast.success(t('pos.customer_attached', 'Customer attached: {{name}}', { name: attachCustomer.name || attachCustomer.phone }));
    const { attachCustomer: _attached, ...restState } = location.state;
    navigate(location.pathname, { replace: true, state: restState });
  }, [location.state, state.isLoading]);

  // Barcode scanner (keyboard wedge): fast keystrokes ending in Enter while no
  // field has focus. Adds the matching menu item to the ticket.
  const scanBufferRef = useRef({ chars: '', last: 0 });
  const scanHandlerRef = useRef(null);
  scanHandlerRef.current = (code) => {
    const clean = String(code || '').trim();
    const match = (state.menuItems || []).find((m) => m.barcode && String(m.barcode) === clean && m.is_enabled);
    if (!match) {
      toast.error(t('pos_ops.barcode_not_found', 'No item with barcode {{code}}', { code: clean }), { id: 'barcode-miss' });
      return;
    }
    if (match.variants?.length || match.addons?.length) {
      btnOpenVariantAndAddonModal(match.id);
    } else {
      addItemToCart(match);
    }
  };
  useEffect(() => {
    const onScanKey = (e) => {
      const tag = document.activeElement?.tagName;
      if (['INPUT', 'TEXTAREA', 'SELECT'].includes(tag) || document.activeElement?.isContentEditable) return;
      const now = Date.now();
      const buf = scanBufferRef.current;
      if (now - buf.last > 80) buf.chars = '';
      buf.last = now;
      if (e.key === 'Enter') {
        if (buf.chars.length >= 4) {
          e.preventDefault();
          e.stopPropagation();
          const code = buf.chars;
          buf.chars = '';
          scanHandlerRef.current?.(code);
        }
        buf.chars = '';
        return;
      }
      if (e.key.length === 1) buf.chars += e.key;
    };
    window.addEventListener('keydown', onScanKey, true);
    return () => window.removeEventListener('keydown', onScanKey, true);
  }, []);

  // Global Keyboard Shortcuts for High-Speed Cashier Operations
  useEffect(() => {
    const handleKeyDown = (e) => {
      const isTyping = ['INPUT', 'TEXTAREA', 'SELECT'].includes(document.activeElement?.tagName);

      if (e.key === 'Escape') {
        if (isPaymentDrawerOpen) {
          setIsPaymentDrawerOpen(false);
          closePaymentModalSync();
        } else if (isModifierDrawerOpen) {
          setIsModifierDrawerOpen(false);
          closeVariantModalSync();
        } else if (isCustomerDrawerOpen) {
          setIsCustomerDrawerOpen(false);
          closeCustomerModalSync();
        } else if (isQrOrdersDrawerOpen) {
          setIsQrOrdersDrawerOpen(false);
        } else if (isDraftsDrawerOpen) {
          setIsDraftsDrawerOpen(false);
        } else if (editingNoteIndex !== null) {
          setEditingNoteIndex(null);
        } else if (state.searchQuery) {
          setState(prev => ({ ...prev, searchQuery: '' }));
        }
        return;
      }

      if (isTyping) return;

      if (e.key === 'F2' || e.key === '/') {
        e.preventDefault();
        searchInputRef.current?.focus();
      } else if (e.key === 'F3') {
        e.preventDefault();
        btnOpenSearchCustomerModal();
      } else if (e.key === 'F4') {
        e.preventDefault();
        const currentMode = state.storeSettings?.pos_payment_mode || state.storeSettings?.posPaymentMode || 'flexible';
        if (currentMode === 'postpaid') {
          toast(t('pos.postpaid_only_hint', 'Store is in Postpaid mode. Please send order to kitchen (F8).'), { icon: 'ℹ' });
          return;
        }
        if (cartItems && cartItems.length > 0) {
          btnShowPayAndSendToKitchenModal();
        } else {
          toast.error(t('pos.empty_cart'));
        }
      } else if (e.key === 'F8') {
        e.preventDefault();
        const currentMode = state.storeSettings?.pos_payment_mode || state.storeSettings?.posPaymentMode || 'flexible';
        if (currentMode === 'prepaid') {
          toast(t('pos.prepaid_only_hint', 'Store is in Prepaid mode. Please collect payment (F4).'), { icon: 'ℹ' });
          return;
        }
        if (cartItems && cartItems.length > 0) {
          handleDirectSendToKitchen();
        } else {
          toast.error(t('pos.empty_cart'));
        }
      }
    };

    window.addEventListener('keydown', handleKeyDown);
    return () => window.removeEventListener('keydown', handleKeyDown);
  }, [isPaymentDrawerOpen, isModifierDrawerOpen, isCustomerDrawerOpen, isQrOrdersDrawerOpen, isDraftsDrawerOpen, editingNoteIndex, cartItems, state.searchQuery, state.storeSettings]);

  // Delivery-app price markup on every cart line. A line whose price was changed
  // elsewhere (variant edit, etc.) takes that price as its new base; comped or
  // discounted lines and open items keep their price.
  useEffect(() => {
    const markup = deliveryApp ? Number(deliveryApp.markup || 0) : 0;
    setState((prev) => {
      let changed = false;
      const next = (prev.cartItems || []).map((line) => {
        if (line.adjust || line.is_open_item) return line;
        const price = Number(line.price);
        const touched = line.markup_price !== undefined && price !== line.markup_price;
        const base = touched || line.base_price === undefined ? price : line.base_price;
        if (markup > 0) {
          const want = applyMarkup(base, markup);
          if (price === want && line.base_price === base && line.markup_price === want) return line;
          changed = true;
          return { ...line, base_price: base, markup_price: want, price: want };
        }
        if (line.base_price === undefined && line.markup_price === undefined) return line;
        changed = true;
        const { base_price, markup_price, ...rest } = line;
        return { ...rest, price: base };
      });
      return changed ? { ...prev, cartItems: next } : prev;
    });
  }, [deliveryApp, state.cartItems]);

  // Helper for dual screen cart summary calculations
  const getCartSummary = () => {
    let itemsTotal = 0;
    let taxTotal = 0;
    let serviceChargeTotal = 0;
    let payableTotal = 0;

    (cartItems || []).forEach((item) => {
      const taxRate = Number(item.tax_rate) || 0;
      const taxType = item.tax_type;
      const itemPrice = (Number(item.price) || 0) * (Number(item.quantity) || 1);

      if (taxType === "exclusive") {
        const tax = (itemPrice * taxRate) / 100;
        taxTotal += tax;
        itemsTotal += itemPrice;
        payableTotal += itemPrice + tax;
      } else if (taxType === "inclusive") {
        const tax = itemPrice - (itemPrice * (100 / (100 + taxRate)));
        taxTotal += tax;
        itemsTotal += itemPrice - tax;
        payableTotal += itemPrice;
      } else {
        itemsTotal += itemPrice;
        payableTotal += itemPrice;
      }
    });

    if (state.serviceCharge) {
      const serviceCharge = (Number(itemsTotal) * Number(state.serviceCharge)) / 100;
      serviceChargeTotal += serviceCharge;
      payableTotal += serviceCharge;
    }

    return { itemsTotal, taxTotal, serviceChargeTotal, payableTotal };
  };

  // Helper for order metadata (Customer, Dining Option, Table)
  const getOrderMeta = (customCustomer, customDining, customTable) => {
    const curCustomer = customCustomer !== undefined ? customCustomer : customer;
    const curDining = customDining !== undefined ? customDining : (diningOptionRef.current?.value || "");
    const curTableId = customTable !== undefined ? customTable : (tableRef.current?.value || "");

    const tableObj = storeTables?.find(t => String(t.id) === String(curTableId));
    const tableTitle = tableObj ? `${tableObj.table_title} (${tableObj.seating_capacity} ${t('pos.person')})` : "";

    return {
      customer: curCustomer,
      customerType: customerType,
      diningOption: curDining,
      tableId: curTableId,
      tableTitle: tableTitle,
    };
  };

  const broadcastOrderMeta = (customCustomer, customDining, customTable) => {
    if (dualScreenRoomId && isSocketConnected) {
      const meta = getOrderMeta(customCustomer, customDining, customTable);
      socket.emit('order_meta_update_backend', {
        roomId: dualScreenRoomId,
        ...meta,
      });
    }
  };

  // Dual Screen: Emit cart updates whenever cart items or order meta changes
  useEffect(() => {
    if (dualScreenRoomId && isSocketConnected) {
      const summary = getCartSummary();
      const meta = getOrderMeta();
      socket.emit('cart_update_backend', {
        roomId: dualScreenRoomId,
        cartItems: cartItems,
        itemsTotal: summary.itemsTotal,
        taxTotal: summary.taxTotal,
        serviceChargeTotal: summary.serviceChargeTotal,
        payableTotal: summary.payableTotal,
        ...meta,
      });
    }
  }, [cartItems, customer, customerType, dualScreenRoomId, isSocketConnected, state.serviceCharge]);

  // Dual Screen: Listen for display requesting current cart state
  useEffect(() => {
    if (!socket) return;
    const handleCartRequest = () => {
      if (dualScreenRoomId) {
        const summary = getCartSummary();
        const meta = getOrderMeta();
        socket.emit('cart_update_backend', {
          roomId: dualScreenRoomId,
          cartItems: cartItems,
          itemsTotal: summary.itemsTotal,
          taxTotal: summary.taxTotal,
          serviceChargeTotal: summary.serviceChargeTotal,
          payableTotal: summary.payableTotal,
          ...meta,
        });
      }
    };

    socket.on('cart_request', handleCartRequest);
    return () => {
      socket.off('cart_request', handleCartRequest);
    };
  }, [dualScreenRoomId, cartItems, customer, customerType, socket, state.serviceCharge]);

  // Dual Screen: Emit category filter, search query, and view mode changes
  useEffect(() => {
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit('pos_filter_update_backend', {
        roomId: dualScreenRoomId,
        selectedCategory: selectedCategory === 'favorites' ? 'all' : selectedCategory,
        searchQuery: searchQuery,
        view: state.view,
      });
    }
  }, [selectedCategory, searchQuery, state.view, dualScreenRoomId, isSocketConnected]);

  // Dual Screen: Handle hovering menu item card
  const handleItemHover = (hoveredItemId) => {
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit('item_hover_backend', {
        roomId: dualScreenRoomId,
        hoveredItemId: hoveredItemId,
      });
    }
  };

  // Dual Screen: Handle scrolling menu item list
  const lastScrollEmitRef = useRef(0);
  const handleMenuScroll = (e) => {
    if (!dualScreenRoomId || !isSocketConnected) return;
    const target = e.target;
    const { scrollTop, scrollHeight, clientHeight } = target;
    const maxScroll = scrollHeight - clientHeight;
    if (maxScroll <= 0) return;
    const scrollRatio = scrollTop / maxScroll;

    const now = Date.now();
    if (now - lastScrollEmitRef.current > 30) {
      lastScrollEmitRef.current = now;
      socket.emit('menu_scroll_backend', {
        roomId: dualScreenRoomId,
        scrollRatio,
        scrollTop,
      });
    }
  };

  // Dual Screen: Handle scrolling cart items list
  const lastCartScrollEmitRef = useRef(0);
  const handleCartScroll = (e) => {
    if (!dualScreenRoomId || !isSocketConnected) return;
    const target = e.target;
    const { scrollTop, scrollHeight, clientHeight } = target;
    const maxScroll = scrollHeight - clientHeight;
    if (maxScroll <= 0) return;
    const scrollRatio = scrollTop / maxScroll;

    const now = Date.now();
    if (now - lastCartScrollEmitRef.current > 30) {
      lastCartScrollEmitRef.current = now;
      socket.emit('cart_scroll_backend', {
        roomId: dualScreenRoomId,
        scrollRatio,
        scrollTop,
      });
    }
  };

  // Dual Screen: Storage & Room Catalog helpers
  const getCatalog = () => {
    try {
      return JSON.parse(localStorage.getItem('dual_screen_counters') || '{}');
    } catch (e) {
      return {};
    }
  };

  const setCatalog = (catalog) => {
    localStorage.setItem('dual_screen_counters', JSON.stringify(catalog));
  };

  // Mount: Auto-rejoin active counter if bound in sessionStorage
  useEffect(() => {
    const activeCounter = sessionStorage.getItem('active_counter');
    const catalog = getCatalog();
    if (activeCounter && catalog[activeCounter]) {
      const roomData = catalog[activeCounter];
      setDualScreenRoomId(roomData.roomId);
      setDualScreenUrl(roomData.url);
      if (socket && isSocketConnected) {
        socket.emit('join_pos_backend', { roomId: roomData.roomId });
      }
    }
  }, [isSocketConnected]);

  // Socket reconnect: Re-emit join_pos_backend automatically
  useEffect(() => {
    if (!socket) return;
    const handleConnect = () => {
      const activeCounter = sessionStorage.getItem('active_counter');
      const catalog = getCatalog();
      if (activeCounter && catalog[activeCounter]) {
        socket.emit('join_pos_backend', { roomId: catalog[activeCounter].roomId });
      }
    };
    socket.on('connect', handleConnect);
    return () => {
      socket.off('connect', handleConnect);
    };
  }, [socket]);

  // Dialog State calculation
  const getDialogState = () => {
    const activeCounter = sessionStorage.getItem('active_counter');
    const catalog = getCatalog();

    if (activeCounter && catalog[activeCounter]) {
      return { mode: 'ACTIVE', activeCounter, data: catalog[activeCounter] };
    }
    if (Object.keys(catalog).length > 0) {
      return { mode: 'PICKER', catalog };
    }
    return { mode: 'FRESH' };
  };

  // Handle Dual Screen Modal Open Button
  function handleDualScreenClick() {
    document.getElementById('modal-dual-screen').showModal();
  }

  // Check if counter name already exists
  const isCounterNameDuplicate = (inputName) => {
    const catalog = getCatalog();
    const nameToCheck = (inputName !== undefined ? inputName : newCounterInput).trim().toLowerCase();
    if (!nameToCheck) return false;
    return Object.keys(catalog).some((existingName) => existingName.trim().toLowerCase() === nameToCheck);
  };

  // Create & Pair New Counter
  const handleCreateCounter = (customName) => {
    const catalog = getCatalog();
    const existingCount = Object.keys(catalog).length;
    const fallbackName = `Counter ${existingCount + 1}`;
    const name = (customName || newCounterInput || fallbackName).trim();

    if (!name) {
      toast.error(t('pos.counter_name_required', 'Counter name is required'));
      return;
    }

    if (isCounterNameDuplicate(name)) {
      toast.error(t('pos.counter_name_exists', `Counter name "${name}" already exists!`));
      return;
    }

    const roomId = crypto.randomUUID();
    const url = `${window.location.origin}/customer/pos/${roomId}`;
    const entry = { roomId, url, createdAt: Date.now() };

    catalog[name] = entry;
    setCatalog(catalog);
    sessionStorage.setItem('active_counter', name);

    setDualScreenRoomId(roomId);
    setDualScreenUrl(url);

    if (isSocketConnected) {
      socket.emit('join_pos_backend', { roomId });
    }

    setNewCounterInput('');
    toast.success(t('pos.counter_created', `Counter "${name}" created and paired!`));
  };

  // Join Existing Counter
  const handleJoinCounter = (counterName) => {
    const catalog = getCatalog();
    const entry = catalog[counterName];
    if (entry) {
      sessionStorage.setItem('active_counter', counterName);
      setDualScreenRoomId(entry.roomId);
      setDualScreenUrl(entry.url);

      if (isSocketConnected) {
        socket.emit('join_pos_backend', { roomId: entry.roomId });
      }

      toast.success(t('pos.counter_joined', `Joined as ${counterName}`));
    }
  };

  // Delete / Reset Counter
  const handleDeleteCounter = (counterName) => {
    const catalog = getCatalog();
    const entry = catalog[counterName];
    if (entry) {
      if (isSocketConnected) {
        socket.emit('close_room_backend', { roomId: entry.roomId });
      }
      delete catalog[counterName];
      setCatalog(catalog);

      const activeCounter = sessionStorage.getItem('active_counter');
      if (activeCounter === counterName) {
        sessionStorage.removeItem('active_counter');
        setDualScreenRoomId(null);
        setDualScreenUrl(null);
      }
      toast.success(t('pos.counter_deleted', `Counter "${counterName}" unpaired/deleted`));
    }
  };

  const sendNewOrderEvent = (tokenNo, orderId) => {
    if (isSocketConnected) {
      socket.emit('new_order_backend', {tokenNo, orderId}, user.tenant_id);
    } else {
      // Handle disconnected state (optional)
      initSocket();
      socket.emit('new_order_backend', {tokenNo, orderId}, user.tenant_id);
    }
  }

  const playTapSound = () => {
    tapSound.play();
  }

  async function _initPOS() {
    try {
      let res;
      try {
        res = await initPOS();
        if (res?.status == 200) saveInitCache(res.data);
      } catch (initError) {
        // Offline reload: start from the last menu this device saw.
        const cached = isNetworkError(initError) ? loadInitCache() : null;
        if (!cached) throw initError;
        res = { status: 200, data: cached };
        setIsOnline(false);
        toast(t('pos_ops.offline_menu', 'Offline: showing the last saved menu'), { id: 'pos-offline-menu' });
      }
      let totalQROrders = 0;

      if(res.status == 200) {
        const data = res.data;

        // Initialize cloud storage config for image URLs
        if (data?.imageStorageConfig) {
          setImageStorageConfig(data.imageStorageConfig);
        }

        const currency = CURRENCIES.find((c)=>c.cc==data?.storeSettings?.currency);

        try {
          totalQROrders = await _getQROrdersCount();
        } catch (error) {
          console.log(error);
        }

        const savedView = sessionStorage.getItem('view') || 'compact';

        if (data?.menuLanguage) setMenuLanguageSettings(data.menuLanguage);
        registerMenuTranslations({ menuItems: data.menuItems || [], categories: data.categories || [] });

        setState((prev) => ({
          ...prev,
          view:savedView,
          categories: data.categories,
          menuItems: data.menuItems,
          paymentTypes: data.paymentTypes,
          printSettings: data.printSettings,
          storeSettings: data.storeSettings,
          storeTables: data.storeTables,
          serviceCharge:data.serviceCharge,
          openItemId: data.openItemId || null,
          currency: currency?.symbol || "",
          qrOrdersCount: totalQROrders || 0,
          isLoading: false,
        }));
      }
    } catch (error) {
      console.error(error);
    }
  }

  const _getQROrdersCount = async () => {
    try {
      const res = await getQROrdersCount();
      if(res.status == 200) {
        const data = res.data;

        return data?.totalQROrders || 0;
      }
    } catch (error) {
      console.error(error);
      throw error;
    }
  }
  const syncQrOrdersState = async () => {
    try {
      if (isQrOrdersDrawerOpenRef.current) {
        const res = await getQROrders();
        if (res.status == 200) {
          const list = Array.isArray(res.data) ? res.data : [];
          setState((prevState) => ({
            ...prevState,
            qrOrders: list,
            qrOrdersCount: list.length,
          }));
          return;
        }
      }
      const totalQROrders = await _getQROrdersCount();
      setState((prevState) => ({
        ...prevState,
        qrOrdersCount: totalQROrders || 0,
      }));
    } catch (error) {
      console.log(error);
    }
  };

  const _initSocket = () => {
    const qrOrderAudio = new Audio("/new_order_sound.mp3");
    if (!isSocketConnected) {
      initSocket();
    }
    if (!socket) return;

    socket.emit("authenticate", user.tenant_id);
    socket.off("new_qrorder");
    socket.on("new_qrorder", async (payload) => {
      try {
        qrOrderAudio.play().catch(() => {});
        await syncQrOrdersState();

        const tblText = payload?.tableTitle
          ? `${t("pos.table", "Table")} ${payload.tableTitle}`
          : payload?.tableId
          ? `${t("pos.table", "Table")} #${payload.tableId}`
          : t("pos.qr_orders", "QR Order");

        toast.success(
          (tObj) => (
            <div className="flex items-center justify-between gap-3 min-w-[230px]">
              <div className="flex items-center gap-2 min-w-0">

                <div className="flex flex-col leading-tight min-w-0">
                  <span className="font-extrabold text-xs text-restro-text truncate">
                    {t("pos.new_qr_order", "New QR Order")} · {tblText}
                  </span>
                  <span className="text-[10px] text-gray-500">
                    {t("pos.tap_view_to_approve", "Tap View to review or send to KDS")}
                  </span>
                </div>
              </div>
              <button
                type="button"
                onClick={() => {
                  toast.dismiss(tObj.id);
                  btnShowQROrdersModal();
                }}
                className="px-2.5 py-1 bg-restro-green text-white text-[11px] font-extrabold rounded-lg hover:bg-restro-green-button-hover transition active:scale-95 shadow-2xs cursor-pointer shrink-0"
              >
                {t("pos.view", "View")}
              </button>
            </div>
          ),
          { duration: 6000 }
        );
      } catch (error) {
        console.log(error);
      }
    });

    socket.off("table_status_update");
    socket.on("table_status_update", async (payload) => {
      if (
        payload?.action === "qr_order_approved" ||
        payload?.action === "qr_order_updated" ||
        payload?.action === "qr_orders_cleared"
      ) {
        await syncQrOrdersState();
      }
    });
  };

  if(isLoading) {
    return <Page className='px-4 py-3 flex flex-col min-h-0'>
      <div className='mt-4 h-[calc(100vh-136px)] flex gap-4 skeleton'>
        <div className='border border-restro-border-green-light rounded-2xl h-full w-[70%] overflow-y-auto'></div>
        <div className='border border-restro-border-green-light rounded-2xl h-full w-[30%] relative flex flex-col'></div>
      </div>
    </Page>
  }

  // cart
  function canPrepareMenuItem(menuItem, quantity = 1, selectedVariantId = null, selectedAddonIds = []) {
    const usageMap = {};

    menuItem.recipeItems.forEach((recipe) => {
      const appliesToBase = recipe.variant_id === 0 && recipe.addon_id === 0;
      const appliesToVariant = recipe.variant_id > 0 && recipe.variant_id == selectedVariantId;
      const appliesToAddon = recipe.addon_id > 0 && selectedAddonIds.includes(recipe.addon_id.toString());

      if (appliesToBase || appliesToVariant || appliesToAddon) {
        const invId = recipe.inventory_item_id;
        const requiredQty = parseFloat(recipe.recipe_quantity) * quantity;

        if (!usageMap[invId]) {
          usageMap[invId] = {
            ingredient_title: recipe.ingredient_title,
            total_required: 0,
            current_quantity: parseFloat(recipe.current_quantity || 0),
          };
        }

        usageMap[invId].total_required += requiredQty;
      }
    });

    for (const invId in usageMap) {
      const { ingredient_title, total_required, current_quantity } = usageMap[invId];
      if (current_quantity < total_required) {
        console.warn(
          `Cannot prepare '${menuItem.title}' - Ingredient '${ingredient_title}' is insufficient`
        );
        return false;
      }
    }

    return true;
  }

  /**
   * Sold-out / portions-left guard. `extraQty` is how many more of this menu
   * item would be on the ticket after the action. Returns true when blocked.
   */
  function isBlockedBySoldOut(itemOrId, extraQty = 1, { silent = false } = {}) {
    const id = typeof itemOrId === 'object' ? itemOrId?.id : itemOrId;
    const live = (state.menuItems || []).find((m) => String(m.id) === String(id));
    if (!live) return false;
    const label = live.title;
    if (Number(live.is_sold_out) === 1) {
      if (!silent) toast.error(t('pos_ops.item_sold_out', '{{name}} is sold out', { name: label }));
      return true;
    }
    if (live.stock_limit !== null && live.stock_limit !== undefined) {
      const inCart = (state.cartItems || []).reduce((acc, c) => (String(c.id) === String(id) ? acc + (Number(c.quantity) || 0) : acc), 0);
      if (inCart + extraQty > Number(live.stock_limit)) {
        if (!silent) toast.error(t('pos_ops.only_n_left', 'Only {{count}} {{name}} left', { count: live.stock_limit, name: label }));
        return true;
      }
    }
    return false;
  }

  function addItemToCart(item) {
    const quantityToAdd = Number(item.quantity) || 1;
    if (isBlockedBySoldOut(item, quantityToAdd)) return;
    // A combo tile opens the combo builder first.
    if (Number(item.is_combo) === 1 && !item.combo) {
      setComboItem(item);
      return;
    }
    const modifiedItem = {
      ...item,
      quantity: quantityToAdd,
      notes: item.notes || null,
      course: item.course ?? currentCourse,
    };

    if (!canPrepareMenuItem(item, quantityToAdd)) {
      toast.error(t('inventory.insufficient_stock_message_pos'));
      return;
    }

    if(!cartItems || cartItems.length === 0) {
      setState(prev => ({
        ...prev,
        cartItems: [modifiedItem]
      }));
      playTapSound();
      return;
    }

    // If 'Add to Same Line' is enabled, check if an identical item already exists in ticket
    if (isAddSameLine) {
      const existingIndex = cartItems.findIndex(c => areItemsIdentical(c, modifiedItem));
      if (existingIndex !== -1) {
        const currentQty = Number(cartItems[existingIndex].quantity) || 1;
        const newQty = currentQty + quantityToAdd;

        if (!canPrepareMenuItem(cartItems[existingIndex], newQty, cartItems[existingIndex].variant_id, cartItems[existingIndex].addons_ids)) {
          toast.error(t('inventory.insufficient_stock_message_pos'));
          return;
        }

        const updatedCart = [...cartItems];
        updatedCart[existingIndex] = {
          ...updatedCart[existingIndex],
          quantity: newQty
        };

        setState(prev => ({
          ...prev,
          cartItems: updatedCart
        }));
        playTapSound();
        return;
      }
    }

    // Default or Same Line OFF: append as a separate line
    setState(prev => ({
      ...prev,
      cartItems: [...(prev.cartItems || []), modifiedItem]
    }));
    playTapSound();
  }

  function removeItemFromCart(index) {
    setSelectedLineIndex(null);
    setSeatPickerIndex(null);
    setState({
      ...state,
      cartItems: cartItems.filter((c,i)=> i !== index)
    })
    playTapSound();
  }

  function addCartItemQuantity(index, currentQuantity) {
    const newQuantity = currentQuantity + 1;
    const newCartItems = cartItems;
    if (isBlockedBySoldOut(newCartItems[index], 1)) return;

    if (!canPrepareMenuItem(newCartItems[index], newQuantity, newCartItems[index].variant_id, newCartItems[index].addons_ids)) {
      toast.error(t('inventory.insufficient_stock_message_pos'));
      return;
    }

    newCartItems[index].quantity = newQuantity;

    setState({
      ...state,
      cartItems: [...newCartItems]
    });
    playTapSound();
  }
  function minusCartItemQuantity(index, currentQuantity) {
    const newQuantity = currentQuantity - 1;
    let newCartItems = cartItems;

    newCartItems[index].quantity = newQuantity;

    if(newQuantity == 0) {
      newCartItems = cartItems.filter((v, i)=>i!=index);
    }

    setState({
      ...state,
      cartItems: [...newCartItems]
    });
    playTapSound();
  }
  // cart

  // order notes
  const btnOpenNotesModal = (index, notes) => {
    dialogNotesIndexRef.current.value = index;
    dialogNotesTextRef.current.value = notes;
    document.getElementById('modal-notes').showModal()
  }
  const btnAddNotes = () => {
    const index = dialogNotesIndexRef.current.value;
    const notes = dialogNotesTextRef.current.value || null;

    const newCartItems = [...cartItems];
    if (newCartItems[index]) {
      newCartItems[index] = {
        ...newCartItems[index],
        notes: notes,
      };
    }

    setState((prev) => ({
      ...prev,
      cartItems: newCartItems,
    }));
  };
  // order notes

  // category filter modal
  const btnOpenCategoryFilterModal = () => {
    categoryFilterDropdownRef.current.value = selectedCategory;
    document.getElementById('modal-categories').showModal()
  }
  const btnApplyCategoryFilter = () => {
    const selectedCategoryFromDropdown = categoryFilterDropdownRef.current.value || "";
    setState({
      ...state,
      selectedCategory: selectedCategoryFromDropdown
    })
  }
  const btnClearSelectedCategory = () => {
    setState({
      ...state,
      selectedCategory: "all"
    })
  };
  // category filter modal

  // variant, addon modal
  const broadcastVariantSelection = (targetItemId = null) => {
    if (!dualScreenRoomId || !isSocketConnected) return;
    const itemId = targetItemId || state.selectedItemId;
    if (!itemId) return;

    let selectedVariantId = null;
    const selectedAddonIds = [];

    const itemVariants = document.getElementsByName("variants");
    itemVariants.forEach((item) => {
      if (item.checked) {
        selectedVariantId = item.value;
      }
    });

    const itemAddons = document.getElementsByName("addons");
    itemAddons.forEach((item) => {
      if (item.checked) {
        selectedAddonIds.push(item.value);
      }
    });

    socket.emit("variant_modal_update_backend", {
      roomId: dualScreenRoomId,
      selectedItemId: itemId,
      selectedVariantId: selectedVariantId,
      selectedAddonIds: selectedAddonIds,
    });
  };

  const closeVariantModalSync = () => {
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit("variant_modal_close_backend", { roomId: dualScreenRoomId });
    }
  };

  const resetVariantsAndAddons = () => {
    const itemVariants = document.getElementsByName("variants");
    itemVariants.forEach((item, index) => {
      item.checked = index === 0;
    });

    const itemAddons = document.getElementsByName("addons");
    itemAddons.forEach((item) => {
      item.checked = false;
    });
  };

  const btnOpenVariantAndAddonModal = (menuItemId) => {
    const selectedItem = menuItems.find((item) => String(item.id) === String(menuItemId));
    if (!selectedItem) return;
    if (isBlockedBySoldOut(selectedItem, 1)) return;

    setActiveCustomizingItem(selectedItem);
    setIsModifierDrawerOpen(true);

    setState(prev => ({
      ...prev,
      selectedItemId: menuItemId
    }));

    if (dualScreenRoomId && isSocketConnected) {
      const defaultVariantId = selectedItem?.variants?.[0]?.id || null;
      socket.emit("variant_modal_open_backend", {
        roomId: dualScreenRoomId,
        selectedItemId: menuItemId,
        selectedVariantId: defaultVariantId,
        selectedAddonIds: [],
      });
    }
  };

  const handleAddConfiguredItemToCart = (incomingItem) => {
    const configuredItem = { ...incomingItem, course: incomingItem.course ?? currentCourse };
    const quantityToAdd = Number(configuredItem.quantity) || 1;
    if (isBlockedBySoldOut(configuredItem, quantityToAdd)) return;

    // If 'Add to Same Line' is enabled, check if identical configured item is already in cart
    if (isAddSameLine && state.cartItems && state.cartItems.length > 0) {
      const existingIndex = state.cartItems.findIndex(c => areItemsIdentical(c, configuredItem));
      if (existingIndex !== -1) {
        const currentQty = Number(state.cartItems[existingIndex].quantity) || 1;
        const newQty = currentQty + quantityToAdd;

        if (!canPrepareMenuItem(state.cartItems[existingIndex], newQty, state.cartItems[existingIndex].variant_id, state.cartItems[existingIndex].addons_ids)) {
          toast.error(t('inventory.insufficient_stock_message_pos'));
          return;
        }

        const updatedCart = [...state.cartItems];
        updatedCart[existingIndex] = {
          ...updatedCart[existingIndex],
          quantity: newQty
        };

        setState(prev => ({
          ...prev,
          cartItems: updatedCart
        }));
        playTapSound();
        toast.success(t('pos.item_quantity_updated', 'Added to same line (+{{count}})', { count: quantityToAdd }));
        return;
      }
    }

    setState(prev => ({
      ...prev,
      cartItems: [...(prev.cartItems || []), configuredItem]
    }));
    playTapSound();
    toast.success(t('pos.item_added', 'Item added to ticket'));
  };

  const broadcastModifierDrawerSelection = (itemId, variantId, addonIds) => {
    if (!dualScreenRoomId || !isSocketConnected) return;
    socket.emit("variant_modal_update_backend", {
      roomId: dualScreenRoomId,
      selectedItemId: itemId,
      selectedVariantId: variantId,
      selectedAddonIds: addonIds,
    });
  };
  const btnAddMenuItemToCartWithVariantsAndAddon = () => {
    let price = 0;
    let selectedVariantId = null;
    const selectedAddonsId = [];

    const itemVariants = document.getElementsByName("variants");
    itemVariants.forEach((item)=>{
      if(item.checked) {
        selectedVariantId = item.value;
        return;
      }
    })

    const itemAddons = document.getElementsByName("addons");
    itemAddons.forEach((item)=>{
      if(item.checked) {
        selectedAddonsId.push(item.value);
      }
    })

    // get selected menu item
    const selectedItem = menuItems.find((item)=>item.id == selectedItemId);

    const addons = selectedItem?.addons || [];
    const variants = selectedItem?.variants || [];

    let selectedVariant = null;
    if(selectedVariantId) {
      selectedVariant = variants.find((v)=>v.id == selectedVariantId);
      price = parseFloat(selectedVariant.price);
    } else {
      price = parseFloat(selectedVariant?.price ?? selectedItem.price)
    }

    let selectedAddons = [];
    if(selectedAddonsId.length > 0) {
      selectedAddons = selectedAddonsId.map((addonId)=>addons.find((addon)=>addon.id == addonId))
      selectedAddons.forEach((addon)=>{
        const addonPrice = parseFloat(addon.price);
        price = price + addonPrice
      });
    }

    const canPrepare = canPrepareMenuItem(selectedItem, 1/**quantity */, selectedVariantId, selectedAddonsId);

    if (!canPrepare) {
      toast.error(t('inventory.insufficient_stock_message_pos'));
      closeVariantModalSync();
      document.getElementById('modal-variants-addons')?.close();
      return;
    }

    const itemCart = {...selectedItem, price: price, variant_id: selectedVariantId, variant: selectedVariant, addons_ids: selectedAddonsId, addons: selectedAddons}
    addItemToCart(itemCart)
    closeVariantModalSync();
  };
  // variant, addon modal

  // 1-Tap Quick Hold Draft (No popup or reference input required)
  const handleQuickHoldDraft = () => {
    if (!cartItems || cartItems.length === 0) {
      toast.error(t('pos.empty_cart'));
      return;
    }

    const drafts = getDrafts();

    // Intelligent auto-naming
    let autoTitle = "";
    if (currentSelectedTable) {
      autoTitle = `${currentSelectedTable.table_title}`;
    } else if (activeTableContext) {
      autoTitle = `${activeTableContext.tableTitle} #${activeTableContext.tokenNo}`;
    } else if (customer?.name || customer?.label) {
      const rawCust = customer.name || customer.label;
      autoTitle = rawCust.split(" - ")[0] || rawCust;
    } else if (customerType && customerType !== "WALKIN") {
      autoTitle = customerType;
    } else {
      autoTitle = `${t('pos.order', 'Order')} #${drafts.length + 1}`;
    }

    const nowTime = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    const fullRefName = `${autoTitle} (${nowTime})`;

    const draftItem = {
      nameRef: fullRefName,
      date: nowTime,
      cart: [...cartItems],
      tableId: tableRef.current?.value || null,
      tableTitle: currentSelectedTable?.table_title || selectedTableTitle || null,
      diningOption: diningOptionRef.current?.value || selectedDiningOption || "dinein",
      roomService: roomService || null,
        deliveryApp: deliveryApp || null,
      customer: customer || null,
      customerType: customerType || "WALKIN",
      payableTotal: liveCartSummary.payableTotal,
    };

    const nextDrafts = [draftItem, ...drafts];
    setDrafts(nextDrafts);

    if (dualScreenRoomId && isSocketConnected) {
      socket.emit('cart_clear_backend', { roomId: dualScreenRoomId });
      broadcastOrderMeta(null, "", "");
    }

    if (diningOptionRef.current) diningOptionRef.current.value = "";
    setRoomService(null);
    setDeliveryApp(null);
    if (tableRef.current) tableRef.current.value = "";
    setSelectedTableTitle("");
    setActiveTableContext(null);

    setState((prev) => ({
      ...prev,
      cartItems: [],
      drafts: nextDrafts,
      customer: null,
      customerType: "WALKIN",
      discountType: "fixed",
      discountValue: 0,
      discountAmount: 0,
    }));

    playTapSound();
    toast.success(
      (tObj) => (
        <div className="flex items-center justify-between gap-3 min-w-[220px]">
          <div className="flex items-center gap-2">

            <div className="flex flex-col">
              <span className="font-bold text-xs">{t('pos.draft_saved', 'Order Saved to Drafts')}</span>
              <span className="text-[11px] text-gray-500">{fullRefName}</span>
            </div>
          </div>
          <button
            type="button"
            onClick={() => {
              toast.dismiss(tObj.id);
              btnOpenDraftsModal();
            }}
            className="px-2 py-1 bg-white dark:bg-zinc-800 text-restro-green text-[11px] font-extrabold rounded-md border border-restro-green/40 hover:bg-restro-green hover:text-white transition active:scale-95 shadow-2xs cursor-pointer"
          >
            {t('pos.view_drafts', 'View')}
          </button>
        </div>
      ),
      { duration: 4000 }
    );
  };

  const btnOpenSaveDraftModal = handleQuickHoldDraft;
  const btnAddtoDrafts = handleQuickHoldDraft;

  const btnInitNewOrder = () => {
    if (diningOptionRef.current) {
      diningOptionRef.current.value = "";
    }
    setRoomService(null);
    setDeliveryApp(null);
    if (tableRef.current) {
      tableRef.current.value = "";
    }
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit('cart_clear_backend', { roomId: dualScreenRoomId });
      broadcastOrderMeta(null, "", "");
    }
    setState({
      ...state,
      cartItems: [],
      customer: null,
      customerType: "WALKIN",
      selectedQrOrderItem: null,
      discountType: "fixed",
      discountValue: 0,
      discountAmount: 0,
    });
    playTapSound();
  };

  const btnOpenDraftsModal = () => {
    const drafts = getDrafts();
    setState({
      ...state,
      drafts: [...drafts]
    });
    setIsDraftsDrawerOpen(true);
  };

  const btnDeleteDraftItem = index => {
    const drafts = getDrafts();
    const newDrafts = drafts.filter((v,i)=>i!=index);

    setDrafts(newDrafts);

    setState({
      ...state,
      drafts: [...newDrafts]
    });
  };

  const btnClearDrafts = () => {
    setDrafts([]);
    setState({
      ...state,
      drafts: []
    });
  };

  const btnSelectDraftItemToCart = (draftItem, index) => {
    const { nameRef, cart, tableId, tableTitle, diningOption, customer: draftCust, customerType: draftCustType } = draftItem;
    setRoomService(draftItem.roomService || null);
    setDeliveryApp(draftItem.deliveryApp || null);

    if (diningOption && diningOptionRef.current) {
      diningOptionRef.current.value = diningOption;
      setSelectedDiningOption(diningOption);
    }
    if (tableId && tableRef.current) {
      tableRef.current.value = tableId;
      setSelectedTableTitle(tableTitle || `Table ${tableId}`);
    }

    // Remove the restored draft from drafts list
    const currentDrafts = getDrafts();
    const updatedDrafts = currentDrafts.filter((_, i) => i !== index);
    setDrafts(updatedDrafts);

    setState((prev) => ({
      ...prev,
      cartItems: [...(cart || [])],
      customer: draftCust || null,
      customerType: draftCustType || "WALKIN",
      drafts: updatedDrafts,
    }));

    playTapSound();
    toast.success(`${t('pos.draft_restored', 'Restored')}: ${nameRef}`);
    setIsDraftsDrawerOpen(false);
  };

  // Seamless auto-hold active cart and restore selected draft (Zero data loss)
  const handleHoldCurrentAndRestore = (draftItem, index) => {
    if (cartItems && cartItems.length > 0) {
      const drafts = getDrafts();
      let autoTitle = "";
      if (currentSelectedTable) {
        autoTitle = `${currentSelectedTable.table_title}`;
      } else if (activeTableContext) {
        autoTitle = `${activeTableContext.tableTitle} #${activeTableContext.tokenNo}`;
      } else if (customer?.name || customer?.label) {
        const rawCust = customer.name || customer.label;
        autoTitle = rawCust.split(" - ")[0] || rawCust;
      } else if (customerType && customerType !== "WALKIN") {
        autoTitle = customerType;
      } else {
        autoTitle = `${t('pos.order', 'Order')} #${drafts.length + 1}`;
      }
      const nowTime = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
      const fullRefName = `${autoTitle} (${nowTime})`;

      const currentCartDraft = {
        nameRef: fullRefName,
        date: nowTime,
        cart: [...cartItems],
        tableId: tableRef.current?.value || null,
        tableTitle: currentSelectedTable?.table_title || selectedTableTitle || null,
        diningOption: diningOptionRef.current?.value || selectedDiningOption || "dinein",
        roomService: roomService || null,
        deliveryApp: deliveryApp || null,
        customer: customer || null,
        customerType: customerType || "WALKIN",
        payableTotal: liveCartSummary.payableTotal,
      };

      const remainingDrafts = drafts.filter((_, i) => i !== index);
      const nextDrafts = [currentCartDraft, ...remainingDrafts];
      setDrafts(nextDrafts);

      const { nameRef, cart, tableId, tableTitle, diningOption, customer: draftCust, customerType: draftCustType } = draftItem;

      setRoomService(draftItem.roomService || null);
    setDeliveryApp(draftItem.deliveryApp || null);
      if (diningOption && diningOptionRef.current) {
        diningOptionRef.current.value = diningOption;
        setSelectedDiningOption(diningOption);
      }
      if (tableId && tableRef.current) {
        tableRef.current.value = tableId;
        setSelectedTableTitle(tableTitle || `Table ${tableId}`);
      }

      setState((prev) => ({
        ...prev,
        cartItems: [...(cart || [])],
        customer: draftCust || null,
        customerType: draftCustType || "WALKIN",
        drafts: nextDrafts,
      }));

      playTapSound();
      toast.success(`${t('pos.draft_restored', 'Restored')}: ${nameRef}`);
      setIsDraftsDrawerOpen(false);
    } else {
      btnSelectDraftItemToCart(draftItem, index);
      setIsDraftsDrawerOpen(false);
    }
  };
  // drafts

  // QR Menu Orders
  const btnShowQROrdersModal = async () => {
    setIsQrOrdersDrawerOpen(true);
    playTapSound();
    try {
      const res = await getQROrders();
      if (res.status == 200) {
        const data = Array.isArray(res.data) ? res.data : [];
        setState((prev) => ({
          ...prev,
          qrOrders: [...data],
          qrOrdersCount: data.length,
        }));
      }
    } catch (error) {
      console.log(error);
    }
  };

  const btnClearQROrders = async () => {
    try {
      const res = await cancelAllQROrders();
      if (res.status == 200) {
        toast.success(res.data?.message || t('pos.qr_orders_cleared', 'All QR orders rejected'));
        setState((prevState) => ({
          ...prevState,
          qrOrders: [],
          qrOrdersCount: 0,
        }));
        playTapSound();
      }
    } catch (error) {
      const message = error?.response?.data?.message || t('pos.getting_issues');
      console.log(error);
      toast.error(message);
    }
  };

  const btnCancelQROrder = async (orderId) => {
    try {
      const res = await cancelQROrder(orderId);
      if (res.status == 200) {
        toast.success(res.data?.message || t('pos.qr_order_rejected', 'QR Order rejected'));
        setState((prevState) => {
          const newQROrders = (prevState.qrOrders || []).filter((item) => item.id != orderId);
          return {
            ...prevState,
            qrOrders: [...newQROrders],
            qrOrdersCount: newQROrders.length,
          };
        });
        playTapSound();
      }
    } catch (error) {
      const message = error?.response?.data?.message || t('pos.getting_issues');
      console.log(error);
      toast.error(message);
    }
  };

  const btnApproveQROrder = async (orderId) => {
    try {
      const res = await approveQROrder(orderId);
      if (res.status == 200) {
        toast.success(res.data?.message || "QR Order approved and sent to kitchen!");
        setState((prevState) => {
          const newQROrders = (prevState.qrOrders || []).filter((item) => item.id != orderId);
          if (newQROrders.length === 0) {
            setIsQrOrdersDrawerOpen(false);
          }
          return {
            ...prevState,
            qrOrders: [...newQROrders],
            qrOrdersCount: newQROrders.length,
          };
        });
        playTapSound();
      }
    } catch (error) {
      const message = error?.response?.data?.message || t('pos.getting_issues');
      console.error(error);
      toast.error(message);
    }
  };

  const btnApproveAllQROrders = async () => {
    const ordersToApprove = [...(state.qrOrders || [])];
    if (ordersToApprove.length === 0) return;

    let approvedCount = 0;
    const failedIds = new Set();

    for (const qrOrder of ordersToApprove) {
      try {
        const res = await approveQROrder(qrOrder.id);
        if (res.status == 200) {
          approvedCount += 1;
        } else {
          failedIds.add(qrOrder.id);
        }
      } catch (err) {
        console.error(err);
        failedIds.add(qrOrder.id);
      }
    }

    const remaining = (state.qrOrders || []).filter((o) => failedIds.has(o.id));
    setState((prev) => ({
      ...prev,
      qrOrders: remaining,
      qrOrdersCount: remaining.length,
    }));

    playTapSound();
    if (approvedCount > 0) {
      toast.success(
        `${t('pos.approved_qr_orders', 'Approved & sent to KDS')}: ${approvedCount} ${
          approvedCount === 1 ? t('pos.order', 'order') : t('pos.orders', 'orders')
        }`
      );
    }
    if (remaining.length === 0) {
      setIsQrOrdersDrawerOpen(false);
    }
  };

  const btnSelectQROrder = (qrOrder) => {
    if (!qrOrder) return;

    // 1. Auto-hold active cart if non-empty so cashier never loses work
    let updatedDrafts = state.drafts || [];
    if (cartItems && cartItems.length > 0 && state.selectedQrOrderItem !== qrOrder.id) {
      const existingDrafts = getDrafts();
      let autoTitle = "";
      if (currentSelectedTable) {
        autoTitle = `${currentSelectedTable.table_title}`;
      } else if (activeTableContext) {
        autoTitle = `${activeTableContext.tableTitle} #${activeTableContext.tokenNo}`;
      } else if (customer?.name || customer?.label) {
        const rawCust = customer.name || customer.label;
        autoTitle = rawCust.split(" - ")[0] || rawCust;
      } else {
        autoTitle = `${t('pos.order', 'Order')} #${existingDrafts.length + 1}`;
      }
      const nowTime = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
      const currentCartDraft = {
        nameRef: `${autoTitle} (${nowTime})`,
        date: nowTime,
        cart: [...cartItems],
        tableId: tableRef.current?.value || null,
        tableTitle: currentSelectedTable?.table_title || selectedTableTitle || null,
        diningOption: diningOptionRef.current?.value || selectedDiningOption || "dinein",
        roomService: roomService || null,
        deliveryApp: deliveryApp || null,
        customer: customer || null,
        customerType: customerType || "WALKIN",
        payableTotal: liveCartSummary.payableTotal,
      };
      updatedDrafts = [currentCartDraft, ...existingDrafts];
      setDrafts(updatedDrafts);
      toast(`${t('pos.auto_held_previous', 'Auto-held previous cart')}: ${autoTitle}`, { icon: '' });
    }

    // 2. Sync Dining Option & Table Header
    const delType = (qrOrder.delivery_type || (qrOrder.table_id ? "dinein" : "dinein")).toLowerCase();
    setSelectedDiningOption(delType);
    if (diningOptionRef.current) {
      diningOptionRef.current.value = delType;
    }

    if (qrOrder.table_id) {
      if (tableRef.current) {
        tableRef.current.value = qrOrder.table_id;
      }
      const tblObj = state.storeTables?.find((t) => String(t.id) === String(qrOrder.table_id));
      if (tblObj) {
        setSelectedTableTitle(`${tblObj.table_title} (${tblObj.seating_capacity} ${t('pos.person')}) - ${tblObj.floor}`);
      } else if (qrOrder.table_title) {
        setSelectedTableTitle(qrOrder.table_title);
      }
    } else {
      if (tableRef.current) {
        tableRef.current.value = "";
      }
      setSelectedTableTitle("");
    }

    // 3. Map QR order items into POS cart structure accurately
    const modifiedCart = (qrOrder.items || []).map((item) => {
      const id = item.item_id;
      const hasVariant = Boolean(item.variant_id);
      const selectedVariant = hasVariant
        ? {
            id: item.variant_id,
            item_id: id,
            price: item.variant_price,
            title: item.variant_title,
          }
        : null;

      const cleanAddons = Array.isArray(item.addons) ? item.addons.filter(Boolean) : [];

      return {
        ...item,
        id: id,
        title: item.item_title,
        addons: cleanAddons,
        addons_ids: cleanAddons.map((i) => i.id),
        variant: selectedVariant,
        variant_id: item.variant_id || null,
        notes: item.notes || null,
      };
    });

    const isCust = qrOrder.customer_type === "CUSTOMER" && (qrOrder.customer_id || qrOrder.customer_name);
    const attachedCust = isCust
      ? {
          phone: qrOrder.customer_id || "",
          name: qrOrder.customer_name || qrOrder.customer_id || "Guest",
          label: `${qrOrder.customer_name || "Guest"} - (${qrOrder.customer_id || ""})`,
          value: qrOrder.customer_id || "",
        }
      : null;

    setState((prev) => ({
      ...prev,
      cartItems: modifiedCart,
      selectedQrOrderItem: qrOrder.id,
      customerType: isCust ? "CUSTOMER" : "WALKIN",
      customer: attachedCust,
      drafts: updatedDrafts,
    }));

    broadcastOrderMeta(attachedCust, delType, qrOrder.table_id || "");
    playTapSound();
    setIsQrOrdersDrawerOpen(false);
    toast.success(
      `${t('pos.qr_loaded_to_cart', 'Loaded QR Order')} #${qrOrder.id}${
        qrOrder.table_title ? ` (${t('pos.table', 'Table')} ${qrOrder.table_title})` : ""
      }`
    );
  };
  // QR Menu Orders

  // search customer drawer & modal
  const btnOpenSearchCustomerModal = () => {
    setIsCustomerDrawerOpen(true);
    playTapSound();
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit("customer_modal_open_backend", {
        roomId: dualScreenRoomId,
        customer: customer,
        customerType: customerType,
      });
    }
  };
  const closeCustomerModalSync = () => {
    setIsCustomerDrawerOpen(false);
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit("customer_modal_close_backend", { roomId: dualScreenRoomId });
    }
  };
  const btnClearSearchCustomer = () => {
    setState(prev => ({
      ...prev,
      customerType: "WALKIN",
      customer: null,
      customerGroupDiscountDisabled: false
    }));
    playTapSound();
    closeCustomerModalSync();
  };
  const btnSearchCustomer = async () => {
    const phone = searchCustomerRef.current.value;

    if(!phone) {
      toast.error(t('pos.please_provide_phone'));
      return;
    }

    try {
      toast.loading(t('pos.please_wait'));
      const resp = await searchCustomer(phone);
      toast.dismiss();
      if(resp.status == 200) {
        setCustomer(resp.data);
      }

    } catch (error) {
      console.log(error);
      const message = error.response.data.message || t('pos.error_getting_details');
      toast.dismiss();
      toast.error(message);
    }
  }
  // search customer modal

  // send to kitchen modal
  // send to kitchen modal
  const calculateOrderSummary = (discType = state?.discountType, discVal = state?.discountValue) => {
    let itemsTotal = 0; // without tax - net amount
    let taxTotal = 0;
    let serviceChargeTotal = 0;
    let payableTotal = 0;

    cartItems.forEach((item)=>{
      const taxId = item.tax_id;
      const taxTitle = item.tax_title;
      const taxRate = Number(item.tax_rate);
      const taxType = item.tax_type; // inclusive or exclusive or NULL

      const itemPrice = Number(item.price) * Number(item.quantity);

      if (taxType == "exclusive") {
        const tax = (itemPrice * taxRate) / 100;
        const priceWithTax = itemPrice + tax;

        taxTotal += tax;
        itemsTotal += itemPrice;
        payableTotal += priceWithTax;
      } else if (taxType == "inclusive") {
        const tax = itemPrice - (itemPrice * (100 / (100 + taxRate)));
        const priceWithoutTax = itemPrice - tax;

        taxTotal += tax;
        itemsTotal += priceWithoutTax;
        payableTotal += itemPrice;
      } else {
        itemsTotal += itemPrice;
        payableTotal += itemPrice;
      }
    });

    const currentCustomer = state.customer;
    const currentCustGroup = currentCustomer?.customer_group_id ? {
      id: currentCustomer.customer_group_id,
      name: currentCustomer.customer_group_name,
      color: currentCustomer.customer_group_color,
      is_active: true,
      discount_type: currentCustomer.group_discount_type || 'PERCENTAGE',
      discount_value: Number(currentCustomer.group_discount_value || 0),
      apply_to: currentCustomer.group_apply_to || 'ALL',
      target_category_ids: currentCustomer.group_target_category_ids,
      min_order_amount: Number(currentCustomer.group_min_order_amount || 0),
      max_discount_cap: currentCustomer.group_max_discount_cap,
    } : null;

    // Promotion Engine evaluation
    const promoEval = evaluateCartPromotions({
      promotions: activePromotionsList,
      cartItems: cartItems,
      diningOption: selectedDiningOption,
      enteredCode: enteredCouponCode,
      customerGroupId: currentCustomer?.customer_group_id || null,
      now: new Date()
    });

    const rawPromoDiscount = promoEval?.totalPromotionDiscount || 0;
    const rawAppliedPromotions = promoEval?.appliedPromotions || [];

    // Calculate Direct Customer Group Discount
    const groupCalc = calculateCustomerGroupDiscount({
      customerGroup: currentCustGroup,
      cartItems: cartItems,
    });
    const rawGroupDiscount = groupCalc.discountTotal;

    // Resolve stacking & best value
    const combinedDiscounts = combineCartDiscounts({
      groupDiscount: rawGroupDiscount,
      promoDiscount: rawPromoDiscount,
      appliedPromotions: rawAppliedPromotions,
      customerGroupDisabled: Boolean(state.customerGroupDiscountDisabled),
    });

    const customerGroupDiscountTotal = combinedDiscounts.groupDiscountApplied;
    const promotionDiscountTotal = combinedDiscounts.promoDiscountApplied;
    const appliedPromotions = combinedDiscounts.appliedPromotions;
    const eligiblePromotions = promoEval?.eligiblePromotions || [];

    let discountAmount = 0;
    const numDiscVal = Number(discVal) || 0;
    if (numDiscVal > 0) {
      if (discType === 'percentage') {
        const safePerc = Math.min(Math.max(numDiscVal, 0), 100);
        discountAmount = (itemsTotal * safePerc) / 100;
      } else {
        discountAmount = Math.min(Math.max(numDiscVal, 0), itemsTotal);
      }
    }

    const totalDeductions = discountAmount + promotionDiscountTotal + customerGroupDiscountTotal;
    payableTotal = Math.max(0, payableTotal - totalDeductions);

    // Calculate Total Service charge % from items total
    if (state.serviceCharge) {
      let serviceCharge = (Number(itemsTotal) * Number(state.serviceCharge)) / 100;
      serviceChargeTotal += serviceCharge;
      payableTotal += serviceCharge;
    }

    return {
      itemsTotal,
      discountAmount,
      promotionDiscountTotal,
      customerGroupDiscountTotal,
      customerGroupDiscountRaw: rawGroupDiscount,
      customerGroupDisabled: Boolean(state.customerGroupDiscountDisabled),
      customerGroup: currentCustGroup,
      appliedPromotions,
      eligiblePromotions,
      taxTotal,
      serviceChargeTotal,
      payableTotal
    };
  };

  const handleDiscountChange = (type, val) => {
    const newType = type !== undefined ? type : state.discountType;
    let rawVal = val !== undefined ? val : state.discountValue;

    if (rawVal !== "" && rawVal !== null && rawVal !== undefined) {
      let numVal = parseFloat(rawVal);
      if (isNaN(numVal) || numVal < 0) {
        numVal = 0;
      }
      if (newType === 'percentage' && numVal > 100) {
        numVal = 100;
      } else if (newType === 'fixed' && numVal > state.itemsTotal) {
        numVal = state.itemsTotal;
      }
      rawVal = numVal;
    }

    const summary = calculateOrderSummary(newType, rawVal);

    setState((prev) => ({
      ...prev,
      discountType: newType,
      discountValue: rawVal,
      ...summary
    }));
  };

  const broadcastPaymentModalOpen = (pTypes, selectedType) => {
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit("payment_modal_open_backend", {
        roomId: dualScreenRoomId,
        paymentTypes: pTypes || paymentTypes,
        selectedPaymentType: selectedType !== undefined ? selectedType : state.selectedPaymentType,
      });
    }
  };

  const broadcastPaymentSelection = (selectedType) => {
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit("payment_modal_update_backend", {
        roomId: dualScreenRoomId,
        selectedPaymentType: selectedType,
      });
    }
  };

  const closePaymentModalSync = () => {
    if (dualScreenRoomId && isSocketConnected) {
      socket.emit("payment_modal_close_backend", { roomId: dualScreenRoomId });
    }
  };

  // Charge to Room only makes sense once a guest room is linked to the order.
  const availablePaymentTypes = roomService
    ? (paymentTypes || [])
    : (paymentTypes || []).filter((p) => !Number(p.is_room_charge));

  const isRoomServiceOrder = () => (diningOptionRef.current?.value || selectedDiningOption) === 'roomservice';

  /** Room service without a room: open the picker and stop. */
  const needsRoomFirst = () => {
    if (isRoomServiceOrder() && !roomService) {
      toast(t('room_service.pick_room_first', 'Pick the guest room first'));
      setIsRoomPickerOpen(true);
      return true;
    }
    if ((diningOptionRef.current?.value || selectedDiningOption) === 'deliveryapp' && !deliveryApp) {
      toast(t('delivery_apps.pick_app_first', 'Pick the delivery app first'));
      setIsAppPickerOpen(true);
      return true;
    }
    return false;
  };

  const roomReceiptFields = () => ({
    ...(roomService
      ? { roomNumber: roomService.roomNumber, roomGuestName: roomService.guestName, roomServiceNote: roomService.note || null }
      : {}),
    ...(deliveryApp ? { deliveryAppLabel: platformLabel(deliveryApp.name, deliveryApp.ref) } : {}),
  });

  const showRoomChargeResult = (pmsCharge) => {
    if (!pmsCharge) return;
    if (pmsCharge.success === false) {
      toast.error(pmsCharge.message || t('room_service.charge_failed', 'Room charge was not posted to the hotel.'), { duration: 8000 });
    } else if (pmsCharge.queued) {
      toast(t('room_service.charge_queued', 'Hotel PMS offline: room charge queued and will be sent automatically.'), { duration: 6000 });
    } else if (pmsCharge.status === 'SYNCED') {
      toast.success(t('room_service.charge_posted', 'Charged to room {{room}}', { room: roomService?.roomNumber || '' }));
    }
  };

  const btnShowPayAndSendToKitchenModal = () => {
    if(cartItems?.length == 0) {
      toast.error(t('pos.empty_cart'));
      return;
    }

    if (needsRoomFirst()) return;

    const summary = calculateOrderSummary();
    // Room service for a guest who may charge: Charge to Room is the usual tender.
    const roomType = roomService && roomService.canPostCharges !== false ? availablePaymentTypes.find((p) => Number(p.is_room_charge)) : null;
    const currentStillValid = availablePaymentTypes.some((p) => p.id == state.selectedPaymentType);
    const appPayType = deliveryApp?.paymentTypeId ? availablePaymentTypes.find((p) => String(p.id) === String(deliveryApp.paymentTypeId)) : null;
    const defaultPayType = appPayType?.id || roomType?.id || (currentStillValid ? state.selectedPaymentType : null) || (availablePaymentTypes.length > 0 ? availablePaymentTypes[0].id : null);

    setState(prev => ({
      ...prev,
      selectedPaymentType: defaultPayType,
      ...summary
    }));
    setTenderedAmount(summary.payableTotal > 0 ? summary.payableTotal.toFixed(2) : '');
    setIsPaymentDrawerOpen(true);
    broadcastPaymentModalOpen(availablePaymentTypes, defaultPayType);
  };

  const handleOpenSplitFromPOS = () => {
    if (cartItems?.length === 0) {
      toast.error(t('pos.empty_cart'));
      return;
    }

    const summary = calculateOrderSummary();
    const formattedItems = cartItems.map((it, idx) => ({
      id: idx + 1,
      item_title: it.title,
      variant_title: it.variant?.title || null,
      price: Number(it.price || 0),
      quantity: Number(it.quantity || 1),
    }));

    setSplitBillOrder({
      id: Date.now(),
      table_title: selectedTableTitle || (tableRef.current?.value ? storeTables?.find(t => String(t.id) === String(tableRef.current.value))?.table_title : ''),
      token_no: 'POS',
      subtotal: summary.itemsTotal,
      total: summary.payableTotal,
      tax_total: summary.taxTotal,
      service_charge_total: summary.serviceChargeTotal,
      items: formattedItems,
    });
    setIsSplitDrawerOpen(true);
  };

  const handlePrintSubReceiptFromPOS = (sub, order) => {
    const formattedItems = (sub.items || []).map((it) => ({
      title: it.item_title,
      variant: it.variant_title ? { title: it.variant_title } : null,
      price: it.price,
      quantity: it.quantity,
    }));

    triggerPrintReceipt({
      order_id: `POS (${sub.seat_label})`,
      order_title: `${order?.table_title ? order.table_title + " - " : ""}${sub.seat_label}`,
      token_no: sub.sub_invoice_number,
      customer_type: selectedDiningOption || "dinein",
      customer_name: sub.seat_label,
      items: formattedItems,
      sub_total: sub.subtotal,
      tax_total: sub.tax_total,
      service_charge_total: sub.service_charge_total,
      discount_total: sub.discount_total,
      total: sub.payable_total,
      tip_amount: sub.tip_amount,
      payment_type: sub.payment_type_title || "Cash",
      date: sub.paid_at || new Date().toISOString(),
      printSettings: state.printSettings,
      storeSettings: state.storeSettings,
    });
  };

  const btnPayAndSendToKitchen = async (tenderData = null) => {
    const isPayLater = Boolean(tenderData?.payLater);
    if(!state.selectedPaymentType && !isPayLater) {
      return toast.error(t('orders.select_payment_method'));
    }
    if (needsRoomFirst()) return;
    try {
      const deliveryType = diningOptionRef.current?.value || selectedDiningOption || "dinein";
      const tableId = tableRef.current?.value || null;
      const customerType = state.customerType;
      const customer = state.customer;

      toast.loading(t('pos.please_wait'));
      setIsSubmittingPayment(true);
      const summary = calculateOrderSummary();
      const loyaltyPointsRedeemed = tenderData?.loyaltyPointsRedeemed || 0;
      const sendCart = buildSendCart(cartItems, deliveryType);
      const clientOrderId = newClientOrderId();
      const invoiceArgs = [
        sendCart, deliveryType, customerType, customer, tableId,
        summary.itemsTotal, summary.taxTotal, summary.serviceChargeTotal, summary.payableTotal,
        state.selectedQrOrderItem, state.selectedPaymentType,
        state.discountType, state.discountValue, summary.discountAmount,
        summary.appliedPromotions, summary.promotionDiscountTotal,
        loyaltyPointsRedeemed,
        customer?.customer_group_id || null,
        customer?.customer_group_name || null,
        summary.customerGroupDiscountTotal || 0,
        tenderData?.payments || null,
        tenderData?.payLater || null,
        clientOrderId,
        roomService,
        deliveryApp,
      ];
      let res;
      try {
        res = await createOrderAndInvoice(...invoiceArgs);
      } catch (payError) {
        if (!isNetworkError(payError)) throw payError;
        // Gift cards, pay later and loyalty points need the server to check balances.
        const roomTypeIds = (paymentTypes || []).filter((p) => Number(p.is_room_charge)).map((p) => String(p.id));
        const usesRoomCharge = roomTypeIds.includes(String(state.selectedPaymentType)) || (tenderData?.payments || []).some((l) => roomTypeIds.includes(String(l.paymentTypeId)));
        const needsServer = isPayLater || usesRoomCharge || loyaltyPointsRedeemed > 0 || (tenderData?.payments || []).some((l) => l.giftCardCode);
        if (needsServer) {
          toast.dismiss();
          setIsSubmittingPayment(false);
          toast.error(t('pos_ops.offline_needs_server', 'No connection: gift cards, pay later and points need the server. Use cash or try again.'));
          return;
        }
        const localToken = enqueueOrder({
          clientOrderId,
          kind: 'order_invoice',
          args: invoiceArgs,
          tenantId: user?.tenant_id,
          summary: { items: sendCart.length, total: summary.payableTotal, table: currentSelectedTable?.table_title || null },
        });
        setIsOnline(false);
        toast(t('pos_ops.saved_offline', 'Offline: order {{token}} saved on this device and will be sent automatically', { token: localToken }), { icon: '⚠️', duration: 6000 });
        res = { status: 200, data: { tokenNo: localToken, orderId: null, invoiceId: null, offline: true, message: t('pos_ops.paid_offline', 'Paid · saved offline') } };
      }
      toast.dismiss();
      setIsSubmittingPayment(false);
      if(res.status == 200) {
        const data = res.data;
        toast.success(res.data.message);
        setIsPaymentDrawerOpen(false);
        const oldPayModal = document.getElementById("modal-pay-and-send-kitchen-summary");
        if (oldPayModal?.open) oldPayModal.close();
        closePaymentModalSync();

        if (dualScreenRoomId && isSocketConnected) {
          socket.emit("order_success_backend", {
            roomId: dualScreenRoomId,
            tokenNo: data.tokenNo,
            orderId: data.orderId,
            payableTotal: state.payableTotal,
          });
        }

        const page_format = printSettings?.page_format || null;
        const is_enable_print = printSettings?.is_enable_print || 0;

        const paymentType = paymentTypes.find((v)=>v.id == state.selectedPaymentType);
        let paymentMethodText;
        if(paymentType) {
          paymentMethodText = paymentType.title;
        }
        if (isPayLater) {
          paymentMethodText = Number(tenderData?.payLaterPaidNow) > 0
            ? `${t('pos.pay_later', 'Pay Later')} (+ ${paymentMethodText || ''})`
            : t('pos.pay_later', 'Pay Later');
        }

        const receiptPayload = {
          cartItems: sendCart, deliveryType, customerType, customer, tableId, currency, storeSettings, printSettings,
          itemsTotal: summary.itemsTotal,
          discountType: state.discountType,
          discountValue: state.discountValue,
          discountAmount: summary.discountAmount,
          appliedPromotions: summary.appliedPromotions,
          promotionDiscountTotal: summary.promotionDiscountTotal,
          customer_group_id: customer?.customer_group_id || null,
          customer_group_name: customer?.customer_group_name || null,
          customer_group_discount: summary.customerGroupDiscountTotal || 0,
          taxTotal: summary.taxTotal,
          serviceChargeTotal: summary.serviceChargeTotal,
          payableTotal: summary.payableTotal,
          tokenNo: data.tokenNo,
          orderId: data.orderId,
          tableName: currentSelectedTable?.table_title || activeTableContext?.tableTitle || selectedTableTitle || undefined,
          paymentMethod: paymentMethodText,
          paymentStatus: isPayLater ? (Number(tenderData?.payLaterPaidNow) > 0 ? "partial" : "unpaid") : "paid",
          billingMode: isPayLater ? "pay_later" : "prepaid",
          billingTag: isPayLater ? `PAY LATER - DUE ${currency}${Number(tenderData?.payLaterBalance || 0).toFixed(2)}` : "PAID (PREPAID)",
          dualTenderInfo: tenderData || null,
          loyaltyPointsRedeemed: tenderData?.loyaltyPointsRedeemed || 0,
          loyaltyDiscountAmount: tenderData?.loyaltyDiscountAmount || 0,
          loyaltyPointsEarned: tenderData?.loyaltyPointsEarned || 0,
          ...roomReceiptFields(),
        };

        showRoomChargeResult(data.pmsCharge);

        if (customer?.phone) {
          mutate((key) => typeof key === 'string' && (key.startsWith('/customers') || key.startsWith('/loyalty')));
        }

        setDetailsForReceiptPrint(receiptPayload);

        sendNewOrderEvent(data.tokenNo, data.orderId);

        let newQROrderItemCount = state.qrOrdersCount;
        let newQROrders = [];
        if(state.selectedQrOrderItem) {
          newQROrderItemCount -= 1;
          newQROrders = state?.qrOrders?.filter((item)=>item.id != state.selectedQrOrderItem);
        }

        if (diningOptionRef.current) diningOptionRef.current.value = "";
        setRoomService(null);
        setDeliveryApp(null);
        if (tableRef.current) tableRef.current.value = "";

        setState((prev) => ({
          ...prev,
          cartItems: [],
          customer: null,
          customerType: "WALKIN",
          tokenNo: data.tokenNo,
          orderId: data.orderId,
          selectedQrOrderItem: null,
          qrOrders: newQROrders,
          qrOrdersCount: newQROrderItemCount,
          selectedPaymentType: null,
          discountType: "fixed",
          discountValue: 0,
          discountAmount: 0,
        }))
        setEnteredCouponCode("");

        _initPOS()

        if(is_enable_print) {
          triggerPrintReceipt(receiptPayload);
          // "Pay & Send to Kitchen": the kitchen needs its ticket too.
          if (isKitchenEnabled) {
            printKitchenTicket(receiptPayload);
          }
        }

        const defaultRate = customExchangeRate || storeSettings?.exchange_rate_usd_to_khr || storeSettings?.exchangeRateUsdToKhr || 4100;
        const isKHR = currency === '៛' || String(currency).toLowerCase() === 'khr';

        // Pay Later: nothing (or only the deposit) was received, so don't assume exact cash.
        const receivedFallback = isPayLater ? 0 : state.payableTotal;
        setCompletedPaymentInfo({
          orderId: data.orderId,
          tokenNo: data.tokenNo,
          paymentMethod: paymentMethodText,
          payableTotal: state.payableTotal,
          payLaterBalance: isPayLater ? Number(tenderData?.payLaterBalance || 0) : 0,
          tenderedUSD: tenderData?.tenderedUSD || (isKHR ? 0 : receivedFallback),
          tenderedKHR: tenderData?.tenderedKHR || (isKHR ? receivedFallback : 0),
          totalReceivedUSD: tenderData?.totalReceivedUSD || (isKHR ? receivedFallback / defaultRate : receivedFallback),
          totalReceivedKHR: tenderData?.totalReceivedKHR || (isKHR ? receivedFallback : receivedFallback * defaultRate),
          changeTotalUSD: tenderData?.changeTotalUSD || 0,
          changeTotalKHR: tenderData?.changeTotalKHR || 0,
          changeBreakdownUSD: tenderData?.changeBreakdownUSD || 0,
          changeBreakdownKHR: tenderData?.changeBreakdownKHR || 0,
          currency: currency,
          exchangeRate: defaultRate,
          isBaseKHR: isKHR,
          receiptPayload: receiptPayload,
        });
      }
    } catch (error) {
      setIsSubmittingPayment(false);
      const message = error?.response?.data?.message || t('pos.something_went_wrong');
      console.error(error);

      toast.dismiss();
      toast.error(message);
      if (isRegisterClosedError(error)) {
        mutateRegisterStatus();
        setIsOpenRegisterModalOpen(true);
      }
    }
  };

  // Hold & fire: mark lines of later courses as held when sending a dine-in ticket.
  const buildSendCart = (lines, deliveryType) => {
    const list = lines || [];
    const isDineIn = (deliveryType || 'dinein') === 'dinein';
    if (!isDineIn || !holdLaterCourses || !coursesEnabled) return list.map((l) => ({ ...l, hold: false }));
    const firstCourse = Math.min(...list.map((l) => Number(l.course) || 1));
    return list.map((l) => ({ ...l, hold: (Number(l.course) || 1) > firstCourse }));
  };

  // Repeat the attached customer's last order at today's prices.
  const handleRepeatLastOrder = async () => {
    const phone = state.customer?.phone;
    if (!phone || isRepeatingOrder) return;
    try {
      setIsRepeatingOrder(true);
      const res = await getCustomerLastOrder(phone);
      const items = res?.data?.items || [];
      if (items.length === 0) {
        toast(t('pos_ops.no_previous_order', 'No previous order for this customer'));
        return;
      }
      let skipped = 0;
      const lines = [];
      items.forEach((it) => {
        if (it.custom_title && state.openItemId) {
          lines.push({ id: state.openItemId, title: it.custom_title, custom_title: it.custom_title, price: Number(it.price) || 0, quantity: Number(it.quantity) || 1, notes: it.notes || null, recipeItems: [], addons: [], variants: [], course: currentCourse });
          return;
        }
        const menu = (state.menuItems || []).find((m) => String(m.id) === String(it.item_id));
        if (!menu || !menu.is_enabled || Number(menu.is_sold_out) === 1 || Number(it.is_combo_parent) === 1) {
          skipped += 1;
          return;
        }
        const variant = it.variant_id ? (menu.variants || []).find((v) => String(v.id) === String(it.variant_id)) : null;
        const addons = (menu.addons || []).filter((a) => (it.addons || []).map(String).includes(String(a.id)));
        const price = Number(variant ? variant.price : menu.price) + addons.reduce((sum, a) => sum + Number(a.price || 0), 0);
        lines.push({
          ...menu,
          price,
          quantity: Number(it.quantity) || 1,
          notes: it.notes || null,
          variant_id: variant ? variant.id : null,
          variant: variant || null,
          addons_ids: addons.map((a) => String(a.id)),
          addons,
          course: currentCourse,
        });
      });
      if (lines.length > 0) {
        setState((prev) => ({ ...prev, cartItems: [...(prev.cartItems || []), ...lines] }));
        playTapSound();
      }
      toast.success(
        skipped > 0
          ? t('pos_ops.repeat_added_skipped', 'Added {{count}} items · {{skipped}} not available', { count: lines.length, skipped })
          : t('pos_ops.repeat_added', 'Added {{count}} items from the last order', { count: lines.length })
      );
    } catch (error) {
      toast.error(error?.response?.data?.message || t('pos.something_went_wrong', 'Something went wrong'));
    } finally {
      setIsRepeatingOrder(false);
    }
  };

  // Open item: custom name + price on the tenant's hidden open-item row.
  const handleAddOpenItem = ({ title, price, quantity, stationId, notes }) => {
    if (!state.openItemId) {
      toast.error(t('pos_ops.open_item_unavailable', 'Open items are not available right now'));
      return;
    }
    const station = (kitchenStationsList || []).find((s) => String(s.id) === String(stationId));
    addItemToCart({
      id: state.openItemId,
      title,
      custom_title: title,
      price,
      quantity,
      notes,
      kitchen_station_id: stationId || null,
      kitchen_station_name: station?.name || null,
      is_open_item: true,
      recipeItems: [],
      addons: [],
      variants: [],
    });
  };

  // Kitchen ticket for the lines fired now (held courses print when fired).
  const printKitchenTicket = (payload) => {
    // Combos print as their components, each routed to its own station.
    const expanded = (payload?.cartItems || []).flatMap((l) =>
      l.combo?.components?.length
        ? l.combo.components.map((c) => ({
            id: c.menu_item_id,
            title: c.title,
            variant: c.variant_title ? { title: c.variant_title } : null,
            quantity: l.quantity,
            notes: l.notes,
            course: l.course,
            seat: l.seat,
            hold: l.hold,
            kitchen_station_id: c.kitchen_station_id,
            kitchen_station_name: c.kitchen_station_name,
            dietary_tags: (menuItems || []).find((m) => String(m.id) === String(c.menu_item_id))?.dietary_tags || null,
          }))
        : [l]
    );
    const firedLines = expanded.filter((l) => !l.hold);
    if (firedLines.length === 0) return;
    const heldCount = expanded.length - firedLines.length;
    triggerPrintToken({
      ...payload,
      cartItems: firedLines,
      ...(heldCount > 0 ? { ticketBanner: `COURSE ${Math.min(...firedLines.map((l) => Number(l.course) || 1))}` } : {}),
    });
  };

  const setLineCourse = (index, course) => {
    setState((prev) => {
      const next = [...(prev.cartItems || [])];
      if (!next[index]) return prev;
      next[index] = { ...next[index], course };
      return { ...prev, cartItems: next };
    });
    playTapSound();
  };

  const setLineSeat = (index, seat) => {
    setState((prev) => {
      const next = [...(prev.cartItems || [])];
      if (!next[index]) return prev;
      next[index] = { ...next[index], seat: seat || null };
      return { ...prev, cartItems: next };
    });
    setSeatPickerIndex(null);
    playTapSound();
  };

  // Comp / discount on an unsent cart line (approval token travels with the line)
  const handleCartLineAdjusted = (result) => {
    if (adjustLineIndex === null) return;
    setState((prev) => {
      const next = [...(prev.cartItems || [])];
      const line = next[adjustLineIndex];
      if (!line) return prev;
      if (result.action === 'restore') {
        next[adjustLineIndex] = { ...line, price: Number(line.adjust?.original_price ?? line.price) };
        delete next[adjustLineIndex].adjust;
      } else {
        next[adjustLineIndex] = { ...line, price: result.unitPrice, adjust: result.adjust };
      }
      return { ...prev, cartItems: next };
    });
    if (result.action === 'comp') toast.success(t('pos_ops.line_comped', 'Item comped'));
    else if (result.action === 'discount') toast.success(t('pos_ops.line_discounted', 'Discount applied'));
  };

  // Duplicate Cart Item (Speed action)
  const handleDuplicateCartItem = (index) => {
    const itemToDuplicate = cartItems[index];
    if (!itemToDuplicate) return;
    const newItem = { ...itemToDuplicate };
    // The approval is single use: the copy goes back to full price.
    if (newItem.adjust) {
      newItem.price = Number(newItem.adjust.original_price ?? newItem.price);
      delete newItem.adjust;
    }
    setState(prev => ({
      ...prev,
      cartItems: [...prev.cartItems, newItem]
    }));
    playTapSound();
    toast.success(t('pos.item_duplicated', 'Item duplicated'));
  };

  // Save Inline Notes without modal
  const handleSaveInlineNote = (index, noteText) => {
    const updated = [...cartItems];
    if (updated[index]) {
      updated[index] = {
        ...updated[index],
        notes: noteText?.trim() || null
      };
      setState(prev => ({ ...prev, cartItems: updated }));
      playTapSound();
    }
    setEditingNoteIndex(null);
  };

  // 1-Tap Direct Send to Kitchen (No blocking popup, instant dispatch & auto table prompt)
  const handleDirectSendToKitchen = async () => {
    if (!cartItems || cartItems.length === 0) {
      toast.error(t('pos.empty_cart'));
      return;
    }

    const deliveryType = diningOptionRef.current?.value || selectedDiningOption || "dinein";
    const tableId = tableRef.current?.value;

    if (needsRoomFirst()) return;

    // Smart Table Prompt: if dine-in and no table selected, open Table Picker
    if (deliveryType === "dinein" && !tableId) {
      toast(t('pos.select_table_to_send', 'Please select a table to send order to kitchen'), {
        icon: '',
        duration: 3500,
      });
      setIsTablePickerOpen(true);
      return;
    }

    try {
      setIsSendingToKitchen(true);
      playTapSound();

      const customerType = state.customerType;
      const customer = state.customer;

      const summary = calculateOrderSummary();
      const sendCart = buildSendCart(cartItems, deliveryType);
      const clientOrderId = newClientOrderId();
      const orderArgs = [
        sendCart, deliveryType, customerType, customer, tableId, state.selectedQrOrderItem,
        summary.appliedPromotions, summary.promotionDiscountTotal,
        customer?.customer_group_id || null,
        customer?.customer_group_name || null,
        summary.customerGroupDiscountTotal || 0,
        clientOrderId,
        roomService,
        deliveryApp,
      ];
      let res;
      try {
        res = await createOrder(...orderArgs);
      } catch (sendError) {
        if (!isNetworkError(sendError)) throw sendError;
        // No connection: keep the order on this device and let the kitchen start.
        const localToken = enqueueOrder({
          clientOrderId,
          kind: 'order',
          args: orderArgs,
          tenantId: user?.tenant_id,
          summary: { items: sendCart.length, total: summary.payableTotal, table: currentSelectedTable?.table_title || null },
        });
        setIsOnline(false);
        toast(t('pos_ops.saved_offline', 'Offline: order {{token}} saved on this device and will be sent automatically', { token: localToken }), { icon: '⚠️', duration: 6000 });
        res = { status: 200, data: { tokenNo: localToken, orderId: null, offline: true } };
      }

      if (res.status === 200) {
        const data = res.data;

        if (dualScreenRoomId && isSocketConnected) {
          socket.emit("order_success_backend", {
            roomId: dualScreenRoomId,
            tokenNo: data.tokenNo,
            orderId: data.orderId,
            payableTotal: summary.payableTotal,
          });
        }

        const is_enable_print = printSettings?.is_enable_print || 0;
        const paymentType = paymentTypes.find((v) => v.id == state.selectedPaymentType);
        let paymentMethodText = paymentType ? paymentType.title : (t('orders.unpaid', 'Unpaid') || 'Pay Later');

        const receiptPayload = {
          cartItems: sendCart,
          deliveryType,
          customerType,
          customer,
          tableId,
          currency,
          storeSettings,
          printSettings,
          itemsTotal: summary.itemsTotal,
          discountType: state.discountType,
          discountValue: state.discountValue,
          discountAmount: summary.discountAmount,
          appliedPromotions: summary.appliedPromotions,
          promotionDiscountTotal: summary.promotionDiscountTotal,
          customer_group_id: customer?.customer_group_id || null,
          customer_group_name: customer?.customer_group_name || null,
          customer_group_discount: summary.customerGroupDiscountTotal || 0,
          taxTotal: summary.taxTotal,
          serviceChargeTotal: summary.serviceChargeTotal,
          payableTotal: summary.payableTotal,
          tokenNo: data.tokenNo,
          orderId: data.orderId,
          tableName: currentSelectedTable?.table_title || activeTableContext?.tableTitle || selectedTableTitle || undefined,
          paymentMethod: paymentMethodText,
          paymentStatus: "unpaid",
          billingMode: "postpaid",
          billingTag: "PAY LATER (POSTPAID)",
          ...roomReceiptFields(),
        };

        setDetailsForReceiptPrint(receiptPayload);
        sendNewOrderEvent(data.tokenNo, data.orderId);

        let newQROrderItemCount = state.qrOrdersCount;
        let newQROrders = [];
        if (state.selectedQrOrderItem) {
          newQROrderItemCount -= 1;
          newQROrders = state?.qrOrders?.filter((item) => item.id != state.selectedQrOrderItem);
        }

        const tableLabel = currentSelectedTable?.table_title || activeTableContext?.tableTitle || "";

        if (diningOptionRef.current) diningOptionRef.current.value = "";
        setRoomService(null);
        setDeliveryApp(null);
        if (tableRef.current) tableRef.current.value = "";
        setSelectedTableTitle("");
        setActiveTableContext(null);

        setState((prev) => ({
          ...prev,
          cartItems: [],
          customer: null,
          customerType: "WALKIN",
          tokenNo: data.tokenNo,
          orderId: data.orderId,
          selectedQrOrderItem: null,
          qrOrders: newQROrders,
          qrOrdersCount: newQROrderItemCount,
          discountType: "fixed",
          discountValue: 0,
          discountAmount: 0,
        }));

        playTapSound();
        _initPOS();

        // Background auto print if enabled: the kitchen gets its ticket (KOT);
        // without a kitchen workflow, print the guest check instead.
        if (is_enable_print) {
          if (isKitchenEnabled) {
            printKitchenTicket(receiptPayload);
          } else {
            triggerPrintReceipt(receiptPayload);
          }
        }

        // Sleek non-blocking success notification with fast Print KOT shortcut (if kitchen enabled)
        toast.success(
          (tObj) => (
            <div className="flex items-center justify-between gap-3 min-w-[240px]">
              <div className="flex items-center gap-2">

                <span className="font-bold text-xs">
                  {isKitchenEnabled
                    ? `${t('pos.order_sent_to_kitchen', 'Sent to Kitchen')} #${data.tokenNo}`
                    : `${t('pos.order_placed', 'Order Placed')} #${data.tokenNo}`
                  }
                  {tableLabel ? ` (Table ${tableLabel})` : ""}
                </span>
              </div>
              {isKitchenEnabled && (
                <button
                  type="button"
                  onClick={() => {
                    toast.dismiss(tObj.id);
                    printKitchenTicket(receiptPayload);
                  }}
                  className="px-2 py-1 bg-white dark:bg-zinc-800 text-restro-green text-[11px] font-extrabold rounded-md border border-restro-green/40 hover:bg-restro-green hover:text-white transition active:scale-95 shadow-2xs cursor-pointer"
                >
                  {t('pos.print_token', 'Print KOT')}
                </button>
              )}
            </div>
          ),
          { duration: 4500 }
        );
      }
    } catch (error) {
      const message = error?.response?.data?.message || t('pos.something_went_wrong');
      console.error(error);
      toast.dismiss();
      toast.error(message);
    } finally {
      setIsSendingToKitchen(false);
    }
  };

  const btnShowSendToKitchenModal = () => {
    handleDirectSendToKitchen();
  };

  const btnSendToKitchen = async () => {
    handleDirectSendToKitchen();
  };
  const btnPrintTokenOnly = () => {
    const details = getDetailsForReceiptPrint();
    if (details) {
      triggerPrintToken(details);
    }
  };
  // send to kitchen modal

  const setCustomer = (customerObj) => {
    if (customerObj) {
      const phone = customerObj.phone || customerObj.value || "";
      const rawName = customerObj.name || customerObj.label || "";
      const cleanName =
        phone && rawName.endsWith(` - (${phone})`)
          ? rawName.slice(0, -` - (${phone})`.length).trim()
          : rawName;

      const normalizedCustomer = {
        id: customerObj.id || null,
        phone,
        name: cleanName || phone,
        email: customerObj.email || null,
        birth_date: customerObj.birth_date || null,
        gender: customerObj.gender || null,
        label: `${cleanName || phone} - (${phone})`,
        value: phone,
        customer_group_id: customerObj.customer_group_id || null,
        customer_group_name: customerObj.customer_group_name || null,
        customer_group_code: customerObj.customer_group_code || null,
        customer_group_color: customerObj.customer_group_color || null,
        group_discount_type: customerObj.group_discount_type || null,
        group_discount_value: customerObj.group_discount_value || 0,
        group_apply_to: customerObj.group_apply_to || 'ALL',
        group_target_category_ids: customerObj.group_target_category_ids || null,
        group_min_order_amount: customerObj.group_min_order_amount || 0,
        group_max_discount_cap: customerObj.group_max_discount_cap || null,
      };

      setState(prev => ({
        ...prev,
        customer: normalizedCustomer,
        customerType: "CUSTOMER",
        customerGroupDiscountDisabled: false
      }));
      playTapSound();
      document.getElementById("modal-search-customer")?.close();
      closeCustomerModalSync();
    } else {
      btnClearSearchCustomer();
    }
  };

  const searchCustomersAsync = async (inputValue) => {
    try {
      if(inputValue) {
        const resp = await searchCustomer(inputValue);
        if(resp.status == 200) {
          return resp.data.map((data)=>( {
            ...data,
            label: `${data.name} - (${data.phone})`,
            value: data.phone
          } ));
        }
      }
    } catch (error) {
      console.log(error);
    }
  }
  // search customer modal

  const cartItemsCount = cartItems.reduce((sum, item) => sum + item.quantity, 0);
  const liveCartSummary = calculateOrderSummary();

  const currentSelectedTable = storeTables.find(t => String(t.id) === String(tableRef.current?.value));


  // Category list for the POS rail/chips: "All" first, then enabled categories, each with a stable colour.
  // Favourites in the cashier's order, skipping items that are gone or disabled
  const menuItemById = new Map((menuItems || []).map((m) => [m.id, m]));
  const favoriteMenuItems = favoriteIds.map((id) => menuItemById.get(id)).filter((m) => m && m.is_enabled);
  const isFavoritesView = selectedCategory === 'favorites';
  // Grid input: Favorites tab shows pinned items; while editing it shows the whole menu to pick from
  const gridMenuItems = isFavoritesView && !isFavoriteEditMode ? favoriteMenuItems : menuItems;
  const gridCategory = isFavoritesView ? 'all' : selectedCategory;

  const categoryTiles = [
    { id: 'all', label: t('pos.all'), count: categoryCounts.all || 0, tone: CATEGORY_ALL_TONE },
    { id: 'favorites', label: t('pos.favorites', 'Favorites'), count: favoriteMenuItems.length, tone: CATEGORY_FAVORITES_TONE, icon: IconStarFilled },
    ...categories.filter((category) => category.is_enabled).map((category, index) => ({
      id: category.id,
      label: displayName(category),
      count: categoryCounts[category.id] || 0,
      tone: toneForIndex(index),
    })),
  ];
  // Category colour per item tile (used by text-only tiles)
  const categoryToneById = Object.fromEntries(
    categories.filter((c) => c.is_enabled).map((c, index) => [c.id, toneForIndex(index)])
  );
  const selectedCategoryTile = categoryTiles.find((c) => c.id === selectedCategory) || categoryTiles[0];
  const selectCategory = (id) => setState((prev) => ({ ...prev, selectedCategory: id }));

  return (
    <Page className='px-1.5 sm:px-3 pt-1 sm:pt-2 pb-1.5 sm:pb-2.5 flex flex-col min-h-0 h-full flex-1 overflow-hidden select-none'>
      {/* Hidden legacy select elements to preserve 100% backend, print, and ref compatibility */}
      <select ref={diningOptionRef} className="hidden" value={selectedDiningOption} onChange={() => broadcastOrderMeta()}>
        <option value="">{t('pos.select_dining_option')}</option>
        <option value="dinein">{t('pos.dinein')}</option>
        <option value="delivery">{t('pos.delivery')}</option>
        <option value="takeaway">{t('pos.takeaway')}</option>
        <option value="roomservice">{t('pos.room_service', 'Room Service')}</option>
      </select>

      <select ref={tableRef} className="hidden" onChange={() => broadcastOrderMeta()}>
        <option value="">{t('pos.select_table')}</option>
        {storeTables.map((table, index) => (
          <option value={table.id} key={index}>
            {table.table_title} ({table.seating_capacity} {t('pos.person')}) - {table.floor}
          </option>
        ))}
      </select>

      {/* Persistent Unified Order Context Header Bar */}
      <POSOrderHeader
        isNavCollapsed={isNavCollapsed}
        onToggleNav={onToggleNav}
        selectedDiningOption={selectedDiningOption}
        onSelectDiningOption={handleSelectDiningOption}
        currentSelectedTable={currentSelectedTable}
        onOpenTablePicker={() => setIsTablePickerOpen(true)}
        guestCount={guestCount}
        onUpdateGuestCount={setGuestCount}
        customer={customer}
        customerType={customerType}
        onOpenCustomerSearch={btnOpenSearchCustomerModal}
        onClearCustomer={btnClearSearchCustomer}
        user={user}
        searchQuery={searchQuery}
        onSearchChange={(query) => setState(prev => ({ ...prev, searchQuery: query }))}
        searchInputRef={mobileSearchInputRef}
        draftsCount={drafts?.length || 0}
        onOpenDrafts={btnOpenDraftsModal}
        qrOrdersCount={state.qrOrdersCount || 0}
        onOpenQrOrders={btnShowQROrdersModal}
        onDualScreenClick={handleDualScreenClick}
        onInitNewOrder={btnInitNewOrder}
        registerSession={registerSession}
        isRegisterEnforced={isRegisterEnforced}
        onOpenRegister={() => (registerSession ? setIsRegisterPanelOpen(true) : setIsOpenRegisterModalOpen(true))}
        isRoomServiceEnabled={isRoomServiceEnabled}
        roomService={roomService}
        onOpenRoomPicker={() => setIsRoomPickerOpen(true)}
        isDeliveryAppEnabled={(deliveryPlatforms || []).length > 0}
        deliveryApp={deliveryApp}
        onOpenDeliveryAppPicker={() => setIsAppPickerOpen(true)}
      />

      <RegisterPanel
        isOpen={isRegisterPanelOpen}
        onClose={() => setIsRegisterPanelOpen(false)}
        status={registerStatus}
        onChanged={() => mutateRegisterStatus()}
        onRequestOpen={() => {
          setIsRegisterPanelOpen(false);
          setIsOpenRegisterModalOpen(true);
        }}
        printSettings={state.printSettings}
        storeName={state.storeSettings?.store_name || ""}
        storeCurrency={state.storeSettings?.currency}
      />

      <OpenRegisterModal
        isOpen={isOpenRegisterModalOpen}
        onClose={() => setIsOpenRegisterModalOpen(false)}
        status={registerStatus}
        storeCurrency={state.storeSettings?.currency}
        exchangeRate={customExchangeRate || state.storeSettings?.exchange_rate_usd_to_khr || 4100}
        onOpened={() => mutateRegisterStatus()}
      />

      {/* Shift Expiration Sticky Alert Banner */}
      {shiftExpiredAlert && !isShiftOverridden && (
        <div className="bg-amber-500 text-slate-950 px-4 py-2 flex items-center justify-between text-xs sm:text-sm font-bold shadow-md z-30 shrink-0 border-b border-amber-600">
          <div className="flex items-center gap-2">
            <span className="text-base">⚠️</span>
            <span>
              {t("shift_roster.shift_expired_pos_banner", "Your scheduled shift + grace period has ended. Please settle open bills. Starting new orders requires Manager PIN.")}
            </span>
          </div>
          <button
            type="button"
            onClick={() => setShowShiftOverrideModal(true)}
            className="px-3 py-1.5 rounded-xl bg-slate-900 text-amber-400 hover:bg-slate-800 transition active:scale-95 text-xs font-bold cursor-pointer shadow-xs"
          >
            {t("shift_roster.manager_override_btn", "Manager PIN Override")}
          </button>
        </div>
      )}

      {/* Manager Override PIN Modal */}
      <ManagerPinModal
        isOpen={showShiftOverrideModal}
        onClose={() => setShowShiftOverrideModal(false)}
        onSuccess={(pin, manager) => {
          setIsShiftOverridden(true);
          setShiftExpiredAlert(false);
          toast.success(
            t("shift_roster.shift_extended_msg", "Manager override approved by {{name}}! POS session unlocked.", {
              name: manager?.name || "Manager",
            })
          );
        }}
        title={t("shift_roster.pos_shift_expired_title", "POS Shift Session Expired")}
        description={t("shift_roster.pos_shift_expired_desc", "Enter Manager PIN to extend POS terminal access.")}
      />

      {/* Main Split Layout: Catalog + Cart Sidebar (side set per terminal) - Fluid Edge-to-Edge Tablet Height */}
      <div className={clsx(
        'mt-1.5 sm:mt-2 flex-1 min-h-0 h-full flex flex-col gap-2.5 sm:gap-3 md:gap-0 overflow-hidden',
        isTicketLeft ? 'md:flex-row-reverse' : 'md:flex-row'
      )}>

        {/* Catalog Panel (70%) */}
        <div className="h-full md:w-[68%] lg:w-[70%] flex flex-row overflow-hidden bg-white dark:bg-slate-900">
          {/* Vertical category rail (tablet/desktop). Scales to any number of categories:
              one column, natural vertical scroll, full names, selection always visible. */}
          <nav
            ref={categoryRailRef}
            aria-label={t('pos.categories', 'Categories')}
            className="hidden md:flex w-[150px] lg:w-[172px] shrink-0 flex-col overflow-y-auto overscroll-contain border-r border-[#E3E5E8] dark:border-slate-800 bg-[#F7F8FA] dark:bg-slate-950/40 divide-y divide-[#ECEEF1] dark:divide-slate-800"
          >
            {categoryTiles.map(({ id, label, count, tone, icon: TileIcon }) => {
              const isSelected = selectedCategory === id;
              return (
                <button
                  key={id}
                  type="button"
                  data-category-id={id}
                  aria-pressed={isSelected}
                  onClick={() => selectCategory(id)}
                  className={clsx(
                    "relative shrink-0 min-h-[48px] pl-3.5 pr-2 py-2 text-left flex items-center gap-2 overflow-hidden transition-colors active:brightness-95 touch-manipulation select-none cursor-pointer",
                    isSelected
                      ? clsx(tone.solid, "text-white")
                      : "text-gray-800 dark:text-slate-100 hover:bg-white dark:hover:bg-slate-900"
                  )}
                >
                  <span className={clsx("absolute left-0 inset-y-0 w-1.5", isSelected ? "bg-white/35" : tone.solid)} />
                  <span className="flex-1 min-w-0 text-[13px] font-bold leading-[1.2] break-words flex items-center gap-1.5">
                    {TileIcon && <TileIcon size={15} className={isSelected ? "text-white" : "text-amber-500"} />}
                    <span className="min-w-0">{label}</span>
                  </span>
                  <span className={clsx(
                    "shrink-0 min-w-[24px] h-[22px] px-1.5 rounded-full text-[11px] font-black flex items-center justify-center",
                    isSelected ? "bg-white/25 text-white" : "bg-[#F4F5F8] dark:bg-slate-800 text-gray-600 dark:text-slate-300"
                  )}>
                    {count}
                  </span>
                </button>
              );
            })}
          </nav>

          <div className="flex-1 min-w-0 h-full flex flex-col overflow-hidden">
          {/* Sub-bar: current category (or phone chips) + tools */}
          <div className="bg-white dark:bg-slate-900 flex items-center justify-between gap-2 sticky top-0 w-full z-10 px-2 sm:px-3 py-2 border-b border-[#E3E5E8] dark:border-slate-800">
            {/* Tablet/desktop: selected category title + menu search (search sits right above
                the grid it filters, which also frees room in the top header) */}
            <div className="hidden md:flex flex-1 min-w-0 items-center gap-3">
              <div className="flex items-center gap-2 min-w-0 shrink">
                <span className={clsx("w-1 h-5 rounded-full shrink-0", selectedCategoryTile?.tone.solid)} />
                <h2 className="truncate text-[15px] font-semibold text-slate-900 dark:text-white">{selectedCategoryTile?.label}</h2>
                <span className="shrink-0 text-[13px] font-medium text-slate-400 tabular-nums">
                  {selectedCategoryTile?.count || 0}
                </span>
                {(isFavoritesView || isFavoriteEditMode) && (
                  <button
                    type="button"
                    onClick={() => setIsFavoriteEditMode((v) => !v)}
                    className={clsx(
                      "shrink-0 min-h-[42px] px-3.5 rounded-xl text-xs font-bold flex items-center gap-1.5 transition active:scale-95 touch-manipulation cursor-pointer",
                      isFavoriteEditMode
                        ? "bg-amber-500 hover:bg-amber-600 text-white shadow-sm"
                        : "bg-amber-50 hover:bg-amber-100 text-amber-800 border border-amber-200 dark:bg-amber-950/40 dark:text-amber-300 dark:border-amber-800"
                    )}
                  >
                    {isFavoriteEditMode ? <IconCheck size={16} stroke={2.6} /> : <IconStar size={16} stroke={2.4} />}
                    {isFavoriteEditMode ? t('pos.done', 'Done') : t('pos.edit_favorites', 'Edit favorites')}
                  </button>
                )}
              </div>
              <div className="relative flex-1 min-w-[160px] max-w-[420px] ml-auto">
                <span className="absolute left-3.5 top-1/2 -translate-y-1/2 text-slate-400 pointer-events-none">
                  <IconSearch size={18} stroke={2} />
                </span>
                <input
                  ref={searchInputRef}
                  type="search"
                  value={searchQuery}
                  onChange={(e) => setState(prev => ({ ...prev, searchQuery: e.target.value }))}
                  placeholder={t('pos.search_items_placeholder', 'Search menu items...')}
                  aria-label={t('pos.search_items_placeholder', 'Search menu items...')}
                  className="w-full h-12 pl-10 pr-11 rounded-xl text-sm border border-slate-200 dark:border-slate-700 focus:border-teal-600 focus:ring-2 focus:ring-teal-600/15 bg-slate-50 hover:bg-white focus:bg-white dark:bg-slate-800 text-slate-900 dark:text-slate-100 placeholder-slate-400 outline-none transition [&::-webkit-search-cancel-button]:hidden"
                />
                {searchQuery ? (
                  <button
                    type="button"
                    onClick={() => setState(prev => ({ ...prev, searchQuery: '' }))}
                    aria-label={t('pos.close', 'Clear')}
                    className="absolute right-[3px] top-1/2 -translate-y-1/2 w-[42px] h-[42px] rounded-lg text-gray-500 hover:text-gray-900 hover:bg-white dark:hover:bg-slate-700 flex items-center justify-center cursor-pointer active:scale-95"
                  >
                    <IconX size={16} stroke={iconStroke} />
                  </button>
                ) : (
                  <span className="hidden xl:flex absolute right-3 top-1/2 -translate-y-1/2 items-center justify-center w-6 h-6 rounded-md bg-white dark:bg-slate-900 text-[11px] font-mono text-slate-400 border border-slate-200 dark:border-slate-700 pointer-events-none">
                    /
                  </span>
                )}
              </div>
            </div>
            {/* Phone: one "filter by category" button (no sideways scroll). It opens a sheet
                of category tiles laid out like the menu items. */}
            <button
              type="button"
              onClick={() => setIsCategorySheetOpen(true)}
              aria-haspopup="dialog"
              aria-expanded={isCategorySheetOpen}
              className="md:hidden flex-1 min-w-0 min-h-[44px] pl-3 pr-2 rounded-xl border border-[#D4D7DC] dark:border-slate-700 bg-[#F4F5F8] dark:bg-slate-800 flex items-center gap-2.5 text-left active:scale-[0.98] transition touch-manipulation"
            >
              <IconFilter size={18} stroke={iconStroke} className="hidden min-[420px]:block text-gray-500 dark:text-slate-400 shrink-0" />
              <span className={clsx("w-2.5 h-2.5 rounded-full shrink-0", selectedCategoryTile?.tone.solid)} />
              <span className="flex-1 min-w-0 truncate text-sm font-bold text-gray-900 dark:text-white">{selectedCategoryTile?.label}</span>
              <span className="shrink-0 px-2 py-0.5 rounded-full bg-white dark:bg-slate-900 text-[11px] font-bold text-gray-600 dark:text-slate-300 tabular-nums">
                {selectedCategoryTile?.count || 0}
              </span>
              <IconChevronDown size={18} stroke={2.2} className="text-gray-500 shrink-0" />
            </button>

            {/* View Switcher Button (Compact vs Detailed Grid) */}
            <div className="flex items-center justify-end gap-2 shrink-0">
              {(!isOnline || offlineQueue.length > 0) && (
                <button
                  type="button"
                  onClick={() => setIsQueueDrawerOpen(true)}
                  title={t('pos_ops.offline_orders', 'Offline orders')}
                  className={clsx(
                    "h-12 px-3 rounded-xl border flex items-center gap-1.5 text-xs font-bold transition active:scale-95 cursor-pointer",
                    offlineQueue.some((e) => e.status === 'failed')
                      ? "bg-rose-50 text-rose-700 border-rose-300"
                      : "bg-amber-50 text-amber-800 border-amber-300 dark:bg-amber-950/40 dark:text-amber-300"
                  )}
                >
                  {isOnline ? <IconCloudUpload size={16} /> : <IconCloudOff size={16} />}
                  {offlineQueue.length > 0 ? offlineQueue.length : t('pos_ops.offline', 'Offline')}
                </button>
              )}
              <div className="h-12 flex items-center gap-0.5 px-[2px] rounded-xl border border-slate-200 dark:border-slate-700 bg-white dark:bg-slate-900">
              <button
                type="button"
                onClick={() => setIsGiftCardOpen(true)}
                title={t('pos_ops.gift_cards', 'Gift cards')}
                aria-label={t('pos_ops.gift_cards', 'Gift cards')}
                className="relative w-[42px] h-[42px] rounded-lg flex items-center justify-center text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800 hover:text-slate-900 dark:hover:text-white transition active:scale-95 touch-manipulation cursor-pointer shrink-0"
              >
                <IconGift size={20} stroke={iconStroke} />
              </button>
              <button
                type="button"
                onClick={() => setIsOpenItemOpen(true)}
                title={t('pos_ops.open_item', 'Open item')}
                aria-label={t('pos_ops.open_item', 'Open item')}
                className="relative w-[42px] h-[42px] rounded-lg flex items-center justify-center text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800 hover:text-slate-900 dark:hover:text-white transition active:scale-95 touch-manipulation cursor-pointer shrink-0"
              >
                <IconPencilPlus size={20} stroke={iconStroke} />
              </button>
              <button
                type="button"
                onClick={() => setSoldOutDrawer({ open: true, itemId: null })}
                title={t('pos_ops.sold_out_board', '86 board')}
                aria-label={t('pos_ops.sold_out_board', '86 board')}
                className="relative w-[42px] h-[42px] rounded-lg flex items-center justify-center text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800 hover:text-slate-900 dark:hover:text-white transition active:scale-95 touch-manipulation cursor-pointer shrink-0"
              >
                <IconBan size={20} stroke={iconStroke} />
                {soldOutCount > 0 && (
                  <span className="absolute top-0.5 right-0.5 min-w-[18px] h-[18px] px-1 rounded-full bg-red-600 text-white text-[10px] font-black flex items-center justify-center ring-2 ring-white dark:ring-slate-900">
                    {soldOutCount}
                  </span>
                )}
              </button>
              <MenuLanguageSwitcher bare />
              <button
                type="button"
                className={clsx(
                  "w-[42px] h-[42px] rounded-lg flex items-center justify-center transition active:scale-95 touch-manipulation cursor-pointer shrink-0",
                  state.view === "compact"
                    ? "text-white bg-[#0D233A] dark:bg-white dark:text-slate-900"
                    : "text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800"
                )}
                title={state.view === "compact" ? t('pos.compact_view', 'Compact View') : t('pos.detailed_view', 'Detailed View')}
                onClick={() => {
                  const newView = state.view === 'detailed' ? 'compact' : 'detailed';
                  setState((prev) => ({
                    ...prev,
                    view: newView
                  }));
                  sessionStorage.setItem('view', newView);
                }}
              >
                <IconLayout2 size={20} stroke={iconStroke} />
              </button>
              </div>
            </div>
          </div>

          {/* Favourites edit mode banner */}
          {isFavoriteEditMode && (
            <div className="shrink-0 mx-2 sm:mx-4 mt-2 px-3 py-2 rounded-xl bg-amber-50 dark:bg-amber-950/40 border border-amber-200 dark:border-amber-800 flex items-center gap-2 text-amber-900 dark:text-amber-200">
              <IconStarFilled size={16} className="text-amber-500 shrink-0" />
              <span className="flex-1 min-w-0 text-xs font-semibold">
                {t('pos.favorites_edit_hint', 'Tap items to add or remove them from your favorites. Use the categories to browse.')}
              </span>
              <button
                type="button"
                onClick={() => setIsFavoriteEditMode(false)}
                className="md:hidden shrink-0 min-h-[42px] px-3.5 rounded-xl bg-amber-500 text-white text-xs font-bold active:scale-95"
              >
                {t('pos.done', 'Done')}
              </button>
            </div>
          )}

          {/* Menu Catalog Grid / List */}
          <div className='flex-1 min-h-0 overflow-hidden pt-2'>
            {isFavoritesView && !isFavoriteEditMode && favoriteMenuItems.length === 0 ? (
              <div className="h-full flex flex-col items-center justify-center text-center px-6 gap-3">
                <div className="w-16 h-16 rounded-full bg-amber-50 dark:bg-amber-950/40 flex items-center justify-center">
                  <IconStarFilled size={30} className="text-amber-400" />
                </div>
                <p className="text-base font-bold text-gray-800 dark:text-slate-100">{t('pos.favorites_empty_title', 'No favorites yet')}</p>
                <p className="text-sm text-gray-500 dark:text-slate-400 max-w-xs">
                  {t('pos.favorites_empty_desc', 'Pin the items you ring up most, so they are always one tap away.')}
                </p>
                <button
                  type="button"
                  onClick={() => setIsFavoriteEditMode(true)}
                  className="min-h-[46px] px-5 rounded-xl bg-amber-500 hover:bg-amber-600 text-white text-sm font-bold flex items-center gap-2 active:scale-95 transition"
                >
                  <IconStar size={18} stroke={2.4} />
                  {t('pos.add_favorites', 'Add favorites')}
                </button>
              </div>
            ) : state.view === 'detailed' ? (
              <POSMenuItemDetailedView
                menuItems={gridMenuItems}
                selectedCategory={gridCategory}
                favoriteIds={favoriteIdSet}
                isFavoriteEditMode={isFavoriteEditMode}
                onToggleFavorite={toggleFavorite}
                displayPrefs={displayPrefs}
                categoryToneById={categoryToneById}
                categories={categories}
                searchQuery={searchQuery}
                currency={currency}
                btnOpenVariantAndAddonModal={btnOpenVariantAndAddonModal}
                addItemToCart={addItemToCart}
                onMinusItem={handleMinusItemByMenuId}
                cartItems={cartItems}
                onItemHover={handleItemHover}
                onItemLongPress={(itemId) => setSoldOutDrawer({ open: true, itemId })}
                onScroll={handleMenuScroll}
              />
            ) : (
              <POSMenuItemCompactView
                menuItems={gridMenuItems}
                selectedCategory={gridCategory}
                favoriteIds={favoriteIdSet}
                isFavoriteEditMode={isFavoriteEditMode}
                onToggleFavorite={toggleFavorite}
                displayPrefs={displayPrefs}
                categoryToneById={categoryToneById}
                categories={categories}
                searchQuery={searchQuery}
                currency={currency}
                btnOpenVariantAndAddonModal={btnOpenVariantAndAddonModal}
                addItemToCart={addItemToCart}
                onMinusItem={handleMinusItemByMenuId}
                cartItems={cartItems}
                onItemHover={handleItemHover}
                onItemLongPress={(itemId) => setSoldOutDrawer({ open: true, itemId })}
                onScroll={handleMenuScroll}
              />
            )}
          </div>

          {/* Often ordered together (tablet/desktop). Sits under the grid so it
              never pushes menu items down under the cashier's finger; its
              height stays reserved while the ticket has items. */}
          {cartItems?.length > 0 && (
            <div className="hidden md:flex shrink-0 h-[64px] items-center gap-2.5 px-3 border-t border-amber-200 dark:border-amber-900/50 bg-amber-50/70 dark:bg-amber-950/20">
              <div className="shrink-0 flex items-center gap-1.5 max-w-[150px] lg:max-w-[190px] min-w-0">
                <span className="w-8 h-8 rounded-lg bg-amber-100 dark:bg-amber-900/50 flex items-center justify-center shrink-0">
                  <IconBulb size={17} className="text-amber-600 dark:text-amber-400" />
                </span>
                <span className="min-w-0 leading-tight">
                  <span className="block text-[10px] font-bold uppercase tracking-wider text-amber-700 dark:text-amber-400">
                    {t('pos_ops.often_with', 'Often with')}
                  </span>
                  <span className="block truncate text-xs font-bold text-gray-800 dark:text-slate-100">
                    {pairAnchorName || t('pos.this_order', 'this order')}
                  </span>
                </span>
              </div>

              {pairSuggestions.length > 0 ? (
                <div className="flex-1 min-w-0 flex items-center gap-2 overflow-x-auto no-scrollbar">
                  {pairSuggestions.map((m) => (
                    <span
                      key={m.id}
                      className="shrink-0 flex items-center h-[48px] rounded-xl border border-amber-300 dark:border-amber-700/60 bg-white dark:bg-slate-900 shadow-2xs overflow-hidden"
                    >
                      <button
                        type="button"
                        onClick={() => addSuggestedItem(m)}
                        className="h-full flex items-center gap-2 pl-1.5 pr-2.5 active:scale-95 transition touch-manipulation cursor-pointer hover:bg-amber-50 dark:hover:bg-slate-800"
                      >
                        {m.image ? (
                          <img src={getImageURL(m.image)} alt="" loading="lazy" className="w-9 h-9 rounded-lg object-cover shrink-0" />
                        ) : (
                          <span className="w-9 h-9 rounded-lg bg-emerald-50 dark:bg-emerald-950/40 flex items-center justify-center shrink-0">
                            <IconPlus size={16} stroke={2.6} className="text-[#2CA01C]" />
                          </span>
                        )}
                        <span className="min-w-0 text-left leading-tight">
                          <span className="block truncate max-w-[140px] text-[13px] font-bold text-gray-900 dark:text-white">{displayName(m)}</span>
                          <span className="block text-[11px] font-semibold text-gray-500 dark:text-slate-400 tabular-nums">{currency}{Number(m.price).toFixed(2)}</span>
                        </span>
                        <span className="w-7 h-7 rounded-full bg-[#2CA01C] text-white flex items-center justify-center shrink-0">
                          <IconPlus size={15} stroke={2.8} />
                        </span>
                      </button>
                      <button
                        type="button"
                        onClick={() => dismissSuggestion(m)}
                        aria-label={t('pos_ops.dismiss', 'Dismiss')}
                        title={t('pos_ops.dismiss', 'Dismiss')}
                        className="h-full w-[34px] flex items-center justify-center border-l border-amber-200 dark:border-amber-800/60 text-gray-400 hover:text-gray-700 dark:hover:text-slate-200 cursor-pointer"
                      >
                        <IconX size={14} />
                      </button>
                    </span>
                  ))}
                </div>
              ) : (
                <p className="flex-1 min-w-0 truncate text-xs font-medium text-gray-500 dark:text-slate-400">
                  {t('pos_ops.no_pair_suggestions', 'No pairing suggestions for this order yet')}
                </p>
              )}
            </div>
          )}
          </div>
        </div>

        {/* Phone category picker: bottom sheet of colour-coded tiles (2 columns, like the menu grid) */}
        {isCategorySheetOpen && (
          <>
            <button
              type="button"
              aria-label={t('pos.close', 'Close')}
              onClick={() => setIsCategorySheetOpen(false)}
              className="md:hidden fixed inset-0 z-[60] bg-black/40 backdrop-blur-xs"
            />
            <div
              role="dialog"
              aria-label={t('pos.categories', 'Categories')}
              className="md:hidden fixed inset-x-0 bottom-0 z-[61] max-h-[80vh] flex flex-col rounded-t-3xl bg-white dark:bg-slate-900 shadow-[0_-12px_40px_rgba(15,23,42,0.25)] pb-[env(safe-area-inset-bottom)]"
            >
              <div className="flex flex-col items-center pt-2 pb-1 shrink-0">
                <div className="w-10 h-1.5 rounded-full bg-gray-300 dark:bg-gray-600" />
              </div>
              <div className="flex items-center justify-between px-4 pb-2 shrink-0">
                <h3 className="text-base font-bold text-gray-900 dark:text-white">{t('pos.categories', 'Categories')}</h3>
                <button
                  type="button"
                  onClick={() => setIsCategorySheetOpen(false)}
                  aria-label={t('pos.close', 'Close')}
                  className="w-[42px] h-[42px] rounded-full bg-[#F4F5F8] dark:bg-slate-800 text-gray-600 dark:text-slate-300 flex items-center justify-center active:scale-95"
                >
                  <IconX size={18} stroke={iconStroke} />
                </button>
              </div>
              <div className="grid grid-cols-2 gap-2.5 px-4 pb-4 overflow-y-auto overscroll-contain">
                {categoryTiles.map(({ id, label, count, tone, icon: TileIcon }) => {
                  const isSelected = selectedCategory === id;
                  return (
                    <button
                      key={id}
                      type="button"
                      aria-pressed={isSelected}
                      onClick={() => {
                        selectCategory(id);
                        setIsCategorySheetOpen(false);
                      }}
                      className={clsx(
                        "relative min-h-[68px] pl-4 pr-2.5 py-2 rounded-2xl border text-left flex items-center gap-2 overflow-hidden transition active:scale-95 touch-manipulation select-none",
                        isSelected
                          ? clsx(tone.solid, "text-white border-transparent shadow-md")
                          : clsx(tone.soft, "text-gray-800 dark:text-slate-100 border-[#E3E5E8] dark:border-slate-700")
                      )}
                    >
                      <span className={clsx("absolute left-0 inset-y-0 w-1.5", isSelected ? "bg-white/35" : tone.solid)} />
                      <span className="flex-1 min-w-0 flex items-center gap-1.5 text-[14px] font-bold leading-[1.2]">
                        {TileIcon && <TileIcon size={15} className={clsx("shrink-0", isSelected ? "text-white" : "text-amber-500")} />}
                        <span className="min-w-0 line-clamp-2">{label}</span>
                      </span>
                      <span className={clsx(
                        "shrink-0 min-w-[26px] h-[24px] px-1.5 rounded-full text-[11px] font-black flex items-center justify-center",
                        isSelected ? "bg-white/25 text-white" : "bg-white dark:bg-slate-900 text-gray-600 dark:text-slate-300"
                      )}>
                        {count}
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>
          </>
        )}

        {/* Mobile floating "view cart" bar */}
        {cartItemsCount > 0 && !isMobileCartOpen && (
          <button
            onClick={() => setIsMobileCartOpen(true)}
            className="md:hidden fixed bottom-[calc(70px+env(safe-area-inset-bottom))] inset-x-3 z-30 min-h-[52px] flex items-center justify-between gap-2 rounded-2xl px-4 py-3 text-white bg-[#2CA01C] hover:bg-[#248417] shadow-xl transition active:scale-95 border border-white/20"
          >
            <span className="flex items-center gap-2.5">
              <span className="relative flex items-center justify-center">
                <IconShoppingCart size={22} stroke={iconStroke} />
                <span className="absolute -top-2 -right-2 min-w-[18px] h-[18px] px-1 rounded-full bg-white text-[#2CA01C] text-[10px] font-bold flex items-center justify-center shadow">
                  {cartItemsCount}
                </span>
              </span>
              <span className="font-bold text-base">{currency}{liveCartSummary.payableTotal.toFixed(2)}</span>
            </span>
            <span className="flex items-center gap-1 text-sm font-semibold">
              {t('pos.view')} {t('pos.cart')} <IconChevronUp size={18} stroke={iconStroke} />
            </span>
          </button>
        )}

        {/* Mobile backdrop */}
        {isMobileCartOpen && (
          <button
            type="button"
            aria-label={t('pos.close')}
            onClick={() => setIsMobileCartOpen(false)}
            className="md:hidden fixed inset-0 z-40 bg-black/40 backdrop-blur-xs"
          />
        )}

        {/* Cart & Order Sidebar (30%) */}
        <div className={clsx(
          "flex flex-col border-[#E3E5E8] dark:border-slate-800 bg-white dark:bg-slate-900",
          "fixed inset-x-0 bottom-0 z-50 max-h-[88vh] rounded-t-3xl shadow-[0_24px_60px_rgba(15,23,42,0.25)] dark:shadow-none dark:max-md:border dark:max-md:border-b-0 transition-transform duration-300 ease-out",
          isMobileCartOpen ? "translate-y-0" : "translate-y-full",
          "md:static md:z-auto md:h-full md:w-[32%] lg:w-[30%] md:max-h-none md:rounded-none md:border-0 md:shadow-none md:translate-y-0 md:transition-none md:relative overflow-hidden",
          isTicketLeft ? "md:border-r" : "md:border-l"
        )}>
          {/* Mobile sheet drag handle */}
          <div className="md:hidden flex flex-col items-center flex-shrink-0 pt-2 pb-1">
            <div className="w-10 h-1.5 rounded-full bg-gray-300 dark:bg-gray-600" />
            <div className="w-full flex items-center justify-between px-4 pt-1">
              <h3 className="font-bold text-base">{t('pos.cart')} ({cartItemsCount})</h3>
              <button onClick={() => setIsMobileCartOpen(false)} className="text-red-600 p-1.5 rounded-full bg-[#F4F5F8] hover:bg-gray-200">
                <IconX size={18} stroke={iconStroke} />
              </button>
            </div>
          </div>

          {/* QBO Style Ticket Header Bar */}
          <div className="w-full px-3.5 py-2.5 border-b border-[#E3E5E8] dark:border-slate-800 flex items-center justify-between bg-[#F4F5F8] dark:bg-slate-800/80 shrink-0">
            <div className="flex items-center gap-1.5 min-w-0">
              <span className="text-xs font-bold uppercase tracking-wider text-gray-800 dark:text-slate-100 flex items-center gap-1.5 shrink-0">
                <IconReceipt size={16} className="text-[#008489]" stroke={iconStroke} />
                <span>{t('pos.order_ticket', 'Order Ticket')}</span>
              </span>
              <span className="min-w-[20px] h-[20px] px-1.5 rounded-full bg-[#0D233A] text-white text-[10px] font-bold flex items-center justify-center shrink-0">
                {cartItemsCount}
              </span>
            </div>

            <div className="flex items-center gap-1 shrink-0">
              {/* Consolidate Duplicate Lines (only shown if identical separate lines exist) */}
              {hasDuplicateLines && (
                <button 
                  type="button"
                  onClick={handleConsolidateCartLines}
                  className="h-8 w-8 rounded-lg border border-amber-500/40 bg-amber-500/10 hover:bg-amber-500/20 text-amber-700 dark:text-amber-300 transition active:scale-95 flex items-center justify-center cursor-pointer animate-in fade-in"
                  title={t('pos.merge_lines_tooltip', 'Merge duplicate item lines into single rows')}
                  aria-label={t('pos.merge_lines', 'Merge duplicate lines')}
                >
                  <IconLayersIntersect size={15} stroke={iconStroke} />
                </button>
              )}

              {/* Add to Same Line Toggle */}
              <button 
                type="button"
                onClick={toggleAddSameLine}
                className={clsx(
                  "h-8 px-2 rounded-full border transition active:scale-95 flex items-center gap-1.5 cursor-pointer",
                  isAddSameLine 
                    ? "bg-white dark:bg-slate-900 text-gray-800 dark:text-slate-100 border-[#D4D7DC] dark:border-slate-700 shadow-2xs" 
                    : "bg-transparent text-gray-500 hover:text-gray-800 border-gray-200 dark:border-slate-700"
                )}
                title={isAddSameLine ? t('pos.add_same_line_enabled_tooltip', 'Same Line: ON (identical items combine quantity)') : t('pos.add_same_line_disabled_tooltip', 'Same Line: OFF (creates separate line for each tap)')}
                aria-label={isAddSameLine ? t('pos.add_same_line_enabled_tooltip', 'Same Line: ON') : t('pos.add_same_line_disabled_tooltip', 'Same Line: OFF')}
              >
                <IconLayersIntersect size={15} stroke={iconStroke} className={isAddSameLine ? "text-[#008489]" : "text-gray-400"} />
                <span className={clsx(
                  "w-1.5 h-1.5 rounded-full shrink-0",
                  isAddSameLine ? "bg-[#2CA01C]" : "bg-gray-300 dark:bg-gray-600"
                )} />
              </button>

              {cartItemsCount > 0 && (
                <button 
                  type="button"
                  onClick={btnClearCart}
                  className="h-8 w-8 rounded-lg text-red-500 hover:text-red-600 hover:bg-red-500/10 transition active:scale-95 flex items-center justify-center cursor-pointer"
                  title={t('pos.clear_all', 'Clear ticket')}
                  aria-label={t('pos.clear_all', 'Clear ticket')}
                >
                  <IconTrash size={16} stroke={iconStroke} />
                </button>
              )}
            </div>
          </div>

          {/* Seated Table Context Banner (if active) */}
          {activeTableContext && (
            <div className="px-3.5 py-1.5 bg-amber-50 dark:bg-amber-950/40 border-b border-amber-200 dark:border-amber-800/50 flex items-center justify-between text-xs shrink-0">
              <div className="flex items-center gap-1.5 text-amber-800 dark:text-amber-300 font-bold min-w-0">
                <IconArmchair size={15} className="shrink-0 text-amber-600" />
                <span className="truncate">
                  {t("pos.adding_to_table", "Adding to")} {activeTableContext.tableTitle}
                </span>
                <span className="px-1.5 py-0.2 rounded bg-amber-200/80 dark:bg-amber-900/60 font-mono text-[10px] shrink-0">
                  #{activeTableContext.tokenNo}
                </span>
              </div>
              <button
                type="button"
                onClick={() => setActiveTableContext(null)}
                className="text-amber-500 hover:text-amber-700 dark:hover:text-white p-0.5"
              >
                <IconX size={14} />
              </button>
            </div>
          )}

          {/* Editing QR Order Context Banner (if loaded from QR Orders Drawer) */}
          {state.selectedQrOrderItem && (
            <div className="px-3.5 py-1.5 bg-rose-50 dark:bg-rose-950/40 border-b border-rose-200 dark:border-rose-800/50 flex items-center justify-between text-xs shrink-0">
              <div className="flex items-center gap-1.5 text-rose-800 dark:text-rose-300 font-bold min-w-0">
                <IconQrcode size={15} className="shrink-0 text-[#E11D48] dark:text-rose-400" />
                <span className="truncate">
                  {t("pos.editing_qr_order", "Editing QR Order")}
                </span>
                <span className="px-1.5 py-0.2 rounded bg-rose-200/80 dark:bg-rose-900/60 font-mono text-[10px] shrink-0">
                  #{state.selectedQrOrderItem}
                </span>
              </div>
              <button
                type="button"
                onClick={() => setState((prev) => ({ ...prev, selectedQrOrderItem: null }))}
                title={t("pos.unlink_qr_order", "Detach from QR Order")}
                className="text-rose-500 hover:text-rose-700 dark:hover:text-white p-0.5 cursor-pointer"
              >
                <IconX size={14} />
              </button>
            </div>
          )}

          {/* Attached Customer Context Banner OR Delivery Customer Prompt */}
          {customerType === "CUSTOMER" && customer ? (
            <div
              onClick={btnOpenSearchCustomerModal}
              className="px-3.5 py-2 bg-[#00A699]/10 dark:bg-[#00A699]/15 border-b border-[#00A699]/30 flex items-center justify-between gap-2 text-xs shrink-0 cursor-pointer hover:bg-[#00A699]/15 transition select-none"
              title={t('pos.view_customer_insights', 'Tap to view customer loyalty & favorites')}
            >
              <div className="flex items-center gap-2 min-w-0">
                <div className="w-6 h-6 rounded-full bg-[#00A699] text-white text-[10px] font-black flex items-center justify-center shrink-0">
                  {(customer.name || customer.phone || 'C').trim().slice(0, 2).toUpperCase()}
                </div>
                <div className="min-w-0 flex items-center gap-1.5">
                  <span className="font-bold text-gray-900 dark:text-white truncate">
                    {customer.name}
                  </span>
                  {customer.phone && (
                    <span className="px-1.5 py-0.2 rounded bg-white/80 dark:bg-slate-900/70 text-[#00A699] font-mono text-[10px] font-bold border border-[#00A699]/20 shrink-0">
                      {customer.phone}
                    </span>
                  )}
                  {customer.allergies && (
                    <span
                      className="px-1.5 py-0.5 rounded bg-rose-600 text-white text-[10px] font-black flex items-center gap-0.5 min-w-0"
                      title={customer.allergies}
                    >
                      <IconAlertTriangleFilled size={11} className="shrink-0" />
                      <span className="truncate max-w-[140px]">{customer.allergies}</span>
                    </span>
                  )}
                </div>
              </div>
              <div className="flex items-center gap-1 shrink-0">
                {customer.phone && (
                  <button
                    type="button"
                    onClick={(e) => {
                      e.stopPropagation();
                      handleRepeatLastOrder();
                    }}
                    disabled={isRepeatingOrder}
                    title={t('pos_ops.repeat_last_order', 'Repeat last order')}
                    className="min-h-[32px] px-2 rounded-lg bg-white/80 dark:bg-slate-900/70 border border-[#00A699]/30 text-[#00A699] text-[10px] font-black flex items-center gap-1 active:scale-95 transition cursor-pointer disabled:opacity-50"
                  >
                    <IconHistory size={13} stroke={2.4} />
                    <span className="hidden sm:inline">{t('pos_ops.repeat_last', 'Repeat last')}</span>
                  </button>
                )}
                <span className="text-[10px] font-bold text-[#00A699] hover:underline hidden sm:inline">
                  {t('pos.change', 'Profile')}
                </span>
                <button
                  type="button"
                  onClick={(e) => {
                    e.stopPropagation();
                    btnClearSearchCustomer();
                  }}
                  className="w-5 h-5 rounded-full hover:bg-red-500/15 text-gray-400 hover:text-red-500 flex items-center justify-center transition"
                  title={t('pos.reset_walkin', 'Reset to Walk-in')}
                >
                  <IconX size={13} stroke={2.5} />
                </button>
              </div>
            </div>
          ) : selectedDiningOption === "delivery" ? (
            <button
              type="button"
              onClick={btnOpenSearchCustomerModal}
              className="w-full px-3.5 py-2 bg-amber-50 dark:bg-amber-950/40 hover:bg-amber-100/70 border-b border-amber-200 dark:border-amber-800/50 flex items-center justify-between text-xs shrink-0 transition cursor-pointer text-left"
            >
              <span className="flex items-center gap-1.5 text-amber-800 dark:text-amber-300 font-bold truncate">
                <IconUser size={15} className="shrink-0 text-[#EA580C]" />
                <span className="truncate">
                  {t('pos.delivery_customer_prompt', 'Delivery Order — Tap to attach customer')}
                </span>
              </span>
              <span className="px-2 py-0.5 rounded-md bg-[#EA580C] text-white text-[10px] font-bold shrink-0">
                + {t('pos.assign', 'Assign')}
              </span>
            </button>
          ) : null}

          {/* Course bar (dine-in): new items join the active course; later courses are held */}
          {selectedDiningOption === "dinein" && coursesEnabled && (
            <div className="shrink-0 px-3 py-1 border-b border-[#E3E5E8] dark:border-slate-800 flex items-center gap-1 overflow-x-auto no-scrollbar">
              <span className="text-[10px] font-bold uppercase tracking-wider text-gray-400 shrink-0 mr-0.5">
                {t('pos_ops.course', 'Course')}
              </span>
              {[1, 2, 3, 4].map((c) => (
                <button
                  key={c}
                  type="button"
                  onClick={() => setActiveCourse(c)}
                  aria-pressed={activeCourse === c}
                  className={clsx(
                    "min-h-[42px] min-w-[42px] px-2 rounded-lg text-xs font-black transition active:scale-95 cursor-pointer shrink-0",
                    activeCourse === c
                      ? "bg-[#0D233A] text-white"
                      : "text-gray-500 dark:text-slate-400 hover:bg-[#F4F5F8] dark:hover:bg-slate-800"
                  )}
                >
                  C{c}
                </button>
              ))}
              <label className="ml-auto flex items-center gap-1.5 text-[11px] font-semibold text-gray-600 dark:text-slate-300 shrink-0 cursor-pointer min-h-[42px] pl-2">
                <input
                  type="checkbox"
                  className="w-4 h-4 accent-[#2CA01C]"
                  checked={holdLaterCourses}
                  onChange={(e) => setHoldLaterCourses(e.target.checked)}
                />
                {t('pos_ops.hold_later_courses', 'Hold later courses')}
              </label>
            </div>
          )}

          {/* Cart Items List Area */}
          <div onScroll={handleCartScroll} className='flex-1 flex flex-col divide-y divide-gray-100 dark:divide-slate-800 overflow-y-auto scrollbar-thin'>
            {cartItems?.length === 0 ? (
              <div className="flex flex-col items-center justify-center h-full text-center py-12 px-4 opacity-80">
                <div className="w-14 h-14 rounded-full bg-[#F4F5F8] dark:bg-slate-800 border border-[#E3E5E8] dark:border-slate-700 flex items-center justify-center text-gray-400 mb-3">
                  <IconShoppingCart size={24} stroke={1.6} />
                </div>
                <p className="text-sm font-bold text-gray-800 dark:text-slate-200">{t('pos.empty_cart_title', 'Ticket is empty')}</p>
                <p className="text-xs text-gray-400 mt-1 max-w-[220px]">
                  {t('pos.empty_cart_hint', 'Tap menu items to add them to this order ticket')}
                </p>
              </div>
            ) : (
              <>
                {cartItems.map((cartItem, i) => {
                  const { id, quantity, notes, price } = cartItem;
                  const { title, variant, addons } = displayOrderItem(cartItem);
                  const itemTotal = price * quantity;
                  const itemDiscount = liveCartSummary.itemDiscounts?.[id] || 0;
                  const isEditingThisNote = editingNoteIndex === i;
                  const isSelected = selectedLineIndex === i;
                  const lineCourse = Number(cartItem.course) || 1;
                  const showCourseBadge = selectedDiningOption === "dinein" && coursesEnabled;
                  const toggleLine = () => {
                    setSelectedLineIndex(isSelected ? null : i);
                    setSeatPickerIndex(null);
                  };

                  return (
                    <div
                      key={i}
                      className={clsx(
                        "text-xs px-3 py-2 transition-colors select-none",
                        isSelected ? "bg-sky-50 dark:bg-slate-800/70" : "bg-white dark:bg-slate-900"
                      )}
                    >
                      {/* Line summary: tap to select and open its actions */}
                      <div
                        role="button"
                        tabIndex={0}
                        aria-expanded={isSelected}
                        onClick={toggleLine}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter' || e.key === ' ') {
                            e.preventDefault();
                            toggleLine();
                          }
                        }}
                        className="flex items-start gap-2 cursor-pointer touch-manipulation outline-none"
                      >
                        <span
                          className={clsx(
                            "shrink-0 min-w-[26px] h-[22px] px-1 rounded-md flex items-center justify-center text-[12px] font-black font-mono",
                            isSelected ? "bg-[#0D233A] text-white" : "bg-[#F4F5F8] dark:bg-slate-800 text-gray-700 dark:text-slate-200"
                          )}
                        >
                          {quantity}
                        </span>

                        <div className="flex-1 min-w-0">
                          <p className="font-bold text-gray-800 dark:text-slate-100 truncate text-[13px] leading-[22px]">
                            {title}
                          </p>

                          {/* Variant, addons, course & seat */}
                          {(variant || addons?.length > 0 || showCourseBadge || cartItem.seat) && (
                            <div className="flex flex-wrap gap-1 mt-0.5">
                              {showCourseBadge && (
                                <span className="text-[10px] font-black px-1.5 py-0.5 rounded bg-sky-500/15 text-sky-700 dark:text-sky-300">
                                  C{lineCourse}
                                </span>
                              )}
                              {cartItem.seat && (
                                <span className="text-[10px] font-black px-1.5 py-0.5 rounded bg-emerald-500/15 text-emerald-700 dark:text-emerald-300">
                                  S{cartItem.seat}
                                </span>
                              )}
                              {variant && (
                                <span className="text-[10px] font-semibold px-1.5 py-0.5 rounded bg-[#F4F5F8] dark:bg-slate-800 text-gray-600 dark:text-gray-300">
                                  {variant.title}
                                </span>
                              )}
                              {addons?.map((addon, aIdx) => (
                                <span key={aIdx} className="text-[10px] font-semibold px-1.5 py-0.5 rounded bg-[#F4F5F8] dark:bg-slate-800 text-[#008489] dark:text-emerald-400">
                                  +{addon.title}
                                </span>
                              ))}
                            </div>
                          )}

                          {/* Item-level promotion discount badge */}
                          {itemDiscount > 0 && (
                            <div className="mt-1 flex items-center gap-1">
                              <span className="text-[10px] font-bold px-1.5 py-0.5 rounded bg-emerald-100 dark:bg-emerald-950/70 text-emerald-800 dark:text-emerald-300 flex items-center gap-1">
                                <IconTag size={11} />
                                Deal: -{currency}{Number(itemDiscount).toFixed(2)}
                              </span>
                            </div>
                          )}

                          {/* Combo components */}
                          {cartItem.combo?.components?.length > 0 && (
                            <div className="flex flex-wrap gap-1 mt-1">
                              {cartItem.combo.components.map((c, cIdx) => (
                                <span key={cIdx} className="text-[10px] font-semibold px-1.5 py-0.5 rounded bg-sky-50 dark:bg-sky-950/50 text-sky-800 dark:text-sky-300">
                                  {c.title}{c.extra_price > 0 ? ` +${currency}${Number(c.extra_price).toFixed(2)}` : ''}
                                </span>
                              ))}
                            </div>
                          )}

                          {/* Comp / discount badge */}
                          {cartItem.adjust?.type && (
                            <div className="mt-1 flex items-center gap-1">
                              <span className={clsx(
                                "text-[10px] font-black px-1.5 py-0.5 rounded flex items-center gap-1 uppercase",
                                cartItem.adjust.type === 'comp'
                                  ? "bg-violet-100 dark:bg-violet-950/60 text-violet-800 dark:text-violet-300"
                                  : "bg-amber-100 dark:bg-amber-950/60 text-amber-800 dark:text-amber-300"
                              )}>
                                {cartItem.adjust.type === 'comp' ? <IconGift size={11} /> : <IconDiscount2 size={11} />}
                                {cartItem.adjust.type === 'comp'
                                  ? t('pos_ops.comp', 'Comp')
                                  : cartItem.adjust.discount_type === 'percent'
                                    ? `-${cartItem.adjust.discount_value}%`
                                    : `-${currency}${Number(cartItem.adjust.discount_value || 0).toFixed(2)}`}
                                <span className="font-semibold normal-case opacity-80">· {reasonLabel(t, cartItem.adjust.reason_code)}</span>
                              </span>
                            </div>
                          )}

                          {/* Note */}
                          {notes && !isEditingThisNote && (
                            <div className="mt-1 flex items-center gap-1 text-[11px] text-amber-700 dark:text-amber-300">
                              <IconNote size={12} className="shrink-0 text-amber-600" />
                              <span className="truncate">{notes}</span>
                            </div>
                          )}
                        </div>

                        {/* Line Total & Unit Price */}
                        <div className="text-right shrink-0 leading-tight pt-0.5">
                          {itemDiscount > 0 ? (
                            <>
                              <p className="font-black text-emerald-600 dark:text-emerald-400 text-sm font-mono">
                                {currency}{Math.max(0, itemTotal - itemDiscount).toFixed(2)}
                              </p>
                              <p className="text-[10px] text-gray-400 line-through font-mono">
                                {currency}{itemTotal.toFixed(2)}
                              </p>
                            </>
                          ) : (
                            <>
                              <p className="font-black text-gray-900 dark:text-white text-sm font-mono">{currency}{itemTotal.toFixed(2)}</p>
                              {(quantity > 1 || cartItem.adjust?.type) && (
                                <p className="text-[10px] text-gray-400 font-mono">
                                  {cartItem.adjust?.type && <span className="line-through mr-1">{currency}{Number(cartItem.adjust.original_price || 0).toFixed(2)}</span>}
                                  {currency}{Number(price).toFixed(2)} ea
                                </p>
                              )}
                            </>
                          )}
                        </div>
                      </div>

                      {/* Inline Note Editor Box */}
                      {isEditingThisNote && (
                        <div className="mt-2 p-2 rounded-xl bg-[#F4F5F8] dark:bg-slate-800 space-y-1.5 animate-in fade-in duration-150">
                          <div className="flex flex-wrap gap-1.5">
                            {["No onions", "Less spicy", "No ice", "Extra sauce", "Allergy alert"].map((preset) => (
                              <button
                                key={preset}
                                type="button"
                                onClick={() => setInlineNoteText(prev => prev ? `${prev}, ${preset}` : preset)}
                                className="min-h-[42px] text-xs px-2.5 rounded-lg bg-white dark:bg-slate-900 font-semibold text-gray-600 dark:text-slate-300 active:scale-95 cursor-pointer"
                              >
                                +{preset}
                              </button>
                            ))}
                          </div>
                          <div className="flex items-center gap-1.5">
                            <input
                              type="text"
                              autoFocus
                              value={inlineNoteText}
                              onChange={(e) => setInlineNoteText(e.target.value)}
                              placeholder="Kitchen instructions..."
                              className="flex-1 min-h-[42px] text-sm px-3 rounded-lg bg-white dark:bg-slate-900 text-gray-800 dark:text-white outline-none focus:ring-2 focus:ring-[#2CA01C]/40"
                              onKeyDown={(e) => {
                                if (e.key === 'Enter') {
                                  handleSaveInlineNote(i, inlineNoteText);
                                }
                              }}
                            />
                            <button
                              type="button"
                              onClick={() => handleSaveInlineNote(i, inlineNoteText)}
                              className="min-w-[42px] min-h-[42px] rounded-lg bg-[#2CA01C] text-white flex items-center justify-center hover:bg-[#248417] active:scale-95 cursor-pointer"
                              title="Save note"
                            >
                              <IconCheck size={18} stroke={3} />
                            </button>
                            <button
                              type="button"
                              onClick={() => setEditingNoteIndex(null)}
                              className="min-w-[42px] min-h-[42px] rounded-lg bg-white dark:bg-slate-900 text-gray-400 hover:text-gray-700 flex items-center justify-center active:scale-95 cursor-pointer"
                              title="Cancel"
                            >
                              <IconX size={18} stroke={iconStroke} />
                            </button>
                          </div>
                        </div>
                      )}

                      {/* Actions for the selected line */}
                      {isSelected && (
                        <div className="mt-2 space-y-2 animate-in fade-in duration-150">
                          <div className="flex items-center gap-2 flex-wrap">
                            {/* Quantity stepper */}
                            <div className="flex items-center rounded-xl bg-white dark:bg-slate-900 shadow-2xs">
                              <button
                                type="button"
                                onClick={() => minusCartItemQuantity(i, quantity)}
                                className="w-[46px] h-[46px] flex items-center justify-center text-gray-700 dark:text-slate-200 active:scale-95 transition cursor-pointer touch-manipulation"
                                aria-label={t('pos_ops.decrease', 'Decrease')}
                              >
                                <IconMinus size={20} stroke={2.5} />
                              </button>
                              <span className="min-w-[32px] text-center font-black text-base text-gray-900 dark:text-white font-mono">{quantity}</span>
                              <button
                                type="button"
                                onClick={() => addCartItemQuantity(i, quantity)}
                                className="w-[46px] h-[46px] flex items-center justify-center text-[#2CA01C] active:scale-95 transition cursor-pointer touch-manipulation"
                                aria-label={t('pos_ops.increase', 'Increase')}
                              >
                                <IconPlus size={20} stroke={2.5} />
                              </button>
                            </div>

                            {/* Course (dine-in, when courses are on) */}
                            {selectedDiningOption === "dinein" && coursesEnabled && (
                              <div className="flex items-center gap-1 p-1 rounded-xl bg-white dark:bg-slate-900 shadow-2xs">
                                {[1, 2, 3, 4].map((c) => (
                                  <button
                                    key={c}
                                    type="button"
                                    onClick={() => setLineCourse(i, c)}
                                    aria-pressed={lineCourse === c}
                                    className={clsx(
                                      "min-w-[42px] h-[38px] rounded-lg text-xs font-black transition active:scale-95 cursor-pointer touch-manipulation",
                                      lineCourse === c ? "bg-sky-600 text-white" : "text-gray-500 dark:text-slate-400"
                                    )}
                                  >
                                    C{c}
                                  </button>
                                ))}
                              </div>
                            )}

                            {/* Seat (dine-in) */}
                            {selectedDiningOption === "dinein" && (
                              <button
                                type="button"
                                onClick={() => setSeatPickerIndex(seatPickerIndex === i ? null : i)}
                                aria-expanded={seatPickerIndex === i}
                                className={clsx(
                                  "h-[46px] px-3 rounded-xl text-xs font-black flex items-center gap-1.5 shadow-2xs transition active:scale-95 cursor-pointer touch-manipulation",
                                  cartItem.seat
                                    ? "bg-emerald-600 text-white"
                                    : "bg-white dark:bg-slate-900 text-gray-600 dark:text-slate-300"
                                )}
                              >
                                <IconArmchair2 size={17} stroke={iconStroke} />
                                {cartItem.seat ? `${t('pos_ops.seat', 'Seat')} ${cartItem.seat}` : t('pos_ops.seat', 'Seat')}
                              </button>
                            )}
                          </div>

                          {/* Seat picker */}
                          {seatPickerIndex === i && (
                            <div className="flex flex-wrap items-center gap-1.5">
                              {Array.from({ length: Math.max(4, Math.min(20, Number(guestCount) || 1)) }, (_, k) => k + 1).map((seatNo) => (
                                <button
                                  key={seatNo}
                                  type="button"
                                  onClick={() => setLineSeat(i, seatNo)}
                                  className={clsx(
                                    "min-w-[42px] min-h-[42px] rounded-xl text-sm font-black active:scale-95 transition cursor-pointer",
                                    Number(cartItem.seat) === seatNo
                                      ? "bg-emerald-600 text-white"
                                      : "bg-white dark:bg-slate-900 text-gray-700 dark:text-slate-200"
                                  )}
                                >
                                  {seatNo}
                                </button>
                              ))}
                              <button
                                type="button"
                                onClick={() => setLineSeat(i, null)}
                                className="min-h-[42px] px-3 rounded-xl text-xs font-bold bg-white dark:bg-slate-900 text-gray-500 active:scale-95 cursor-pointer"
                              >
                                {t('pos_ops.no_seat', 'Shared')}
                              </button>
                            </div>
                          )}

                          {/* Line actions */}
                          <div className="grid grid-cols-4 gap-1.5">
                            {[
                              {
                                key: 'note',
                                icon: IconNote,
                                label: t('pos.add_notes', 'Note'),
                                active: !!notes || isEditingThisNote,
                                activeClass: "bg-amber-500 text-white",
                                onClick: () => {
                                  if (isEditingThisNote) {
                                    setEditingNoteIndex(null);
                                  } else {
                                    setEditingNoteIndex(i);
                                    setInlineNoteText(notes || '');
                                  }
                                },
                              },
                              {
                                key: 'adjust',
                                icon: IconGift,
                                label: t('pos_ops.comp_short', 'Comp / Disc'),
                                active: !!cartItem.adjust?.type,
                                activeClass: "bg-violet-600 text-white",
                                onClick: () => setAdjustLineIndex(i),
                              },
                              {
                                key: 'duplicate',
                                icon: IconCopy,
                                label: t('pos_ops.duplicate_short', 'Duplicate'),
                                onClick: () => handleDuplicateCartItem(i),
                              },
                              {
                                key: 'remove',
                                icon: IconTrash,
                                label: t('pos.remove_item', 'Remove'),
                                danger: true,
                                onClick: () => removeItemFromCart(i),
                              },
                            ].map(({ key, icon: Icon, label, active, activeClass, danger, onClick }) => (
                              <button
                                key={key}
                                type="button"
                                onClick={onClick}
                                className={clsx(
                                  "min-h-[52px] rounded-xl flex flex-col items-center justify-center gap-0.5 text-[11px] font-bold shadow-2xs transition active:scale-95 cursor-pointer touch-manipulation",
                                  active
                                    ? activeClass
                                    : danger
                                      ? "bg-white dark:bg-slate-900 text-red-600 dark:text-red-400"
                                      : "bg-white dark:bg-slate-900 text-gray-700 dark:text-slate-200"
                                )}
                              >
                                <Icon size={18} stroke={iconStroke} />
                                <span className="truncate max-w-full px-1">{label}</span>
                              </button>
                            ))}
                          </div>
                        </div>
                      )}
                    </div>
                  );
                })}
              </>
            )}
          </div>

          {/* Persistent Live Financial Calculation Tray & Actions */}
          <div className="flex-shrink-0 w-full p-3.5 border-t border-[#E3E5E8] dark:border-slate-800 bg-[#F4F5F8]/70 dark:bg-slate-800/50 space-y-2.5">
            {/* Often ordered together: phones only (no catalog bar there) */}
            {pairSuggestions.length > 0 && (
              <div className="md:hidden flex items-center gap-1.5 min-w-0">
                <IconBulb size={15} className="text-amber-500 shrink-0" />
                <span className="text-[10px] font-bold uppercase tracking-wider text-gray-500 shrink-0">{t('pos_ops.often_with', 'Often with')}</span>
                <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar min-w-0">
                  {pairSuggestions.slice(0, 2).map((m) => (
                    <span key={m.id} className="flex items-center shrink-0 rounded-xl border border-amber-300 dark:border-amber-700/60 bg-amber-50 dark:bg-amber-950/30 overflow-hidden">
                      <button
                        type="button"
                        onClick={() => addSuggestedItem(m)}
                        className="min-h-[42px] pl-2.5 pr-1.5 text-xs font-bold text-gray-800 dark:text-gray-100 flex items-center gap-1 active:scale-95 cursor-pointer"
                      >
                        <IconPlus size={13} stroke={2.6} className="text-[#2CA01C]" />
                        <span className="truncate max-w-[120px]">{displayName(m)}</span>
                        <span className="text-[10px] text-gray-500 font-mono">{currency}{Number(m.price).toFixed(2)}</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => dismissSuggestion(m)}
                        aria-label={t('pos_ops.dismiss', 'Dismiss')}
                        className="min-h-[42px] px-2 text-gray-400 hover:text-gray-700 cursor-pointer"
                      >
                        <IconX size={12} />
                      </button>
                    </span>
                  ))}
                </div>
              </div>
            )}

            {/* Quick Upsell Encouragement Pill */}
            {(() => {
              const rawSub = liveCartSummary.rawSubtotal || liveCartSummary.itemsTotal || 0;
              const nextDeal = (liveCartSummary.eligiblePromotions || []).find((p) => {
                const minS = Number(p.min_order_amount) || 0;
                return minS > 0 && rawSub < minS && (minS - rawSub) <= 20;
              });
              if (!nextDeal) return null;
              const needed = Number(nextDeal.min_order_amount) - rawSub;
              return (
                <button
                  type="button"
                  onClick={() => setIsPromotionDrawerOpen(true)}
                  className="w-full p-2.5 rounded-xl bg-gradient-to-r from-amber-500/15 via-orange-500/10 to-amber-500/15 border border-amber-300 dark:border-amber-700/60 text-left flex items-center justify-between text-xs transition active:scale-98 cursor-pointer shadow-2xs"
                >
                  <div className="flex items-center gap-2">
                    <IconFlame size={16} className="text-orange-500 animate-pulse shrink-0" />
                    <span className="text-gray-800 dark:text-gray-200">
                      Add <strong className="text-amber-600 dark:text-amber-400 font-mono font-black">{currency}{needed.toFixed(2)}</strong> more for <strong>{nextDeal.title}</strong>!
                    </span>
                  </div>
                  <span className="text-[10px] font-bold text-amber-700 dark:text-amber-400 underline shrink-0">
                    View
                  </span>
                </button>
              );
            })()}

            {/* Live Financial Breakdown */}
            <div className="space-y-1.5 text-xs">
              <div className="flex items-center justify-between text-gray-500">
                <span>{t('pos.items_net_total', 'Subtotal')}</span>
                <span className="font-medium text-gray-800 dark:text-slate-100">{currency}{liveCartSummary.itemsTotal.toFixed(2)}</span>
              </div>

              {/* Discount line with quick toggle */}
              <div className="flex items-center justify-between text-gray-500">
                <div className="flex items-center gap-1">
                  <span>{t('pos.discount_total', 'Discount')}</span>
                  <button
                    type="button"
                    onClick={() => setIsDiscountDrawerOpen(!isDiscountDrawerOpen)}
                    className="text-[10px] text-[#0077C5] hover:underline font-semibold"
                  >
                    ({liveCartSummary.discountAmount > 0 ? `${currency}${liveCartSummary.discountAmount.toFixed(2)} applied` : '+ add'})
                  </button>
                </div>
                <span className={liveCartSummary.discountAmount > 0 ? "font-semibold text-[#2CA01C]" : "text-gray-400"}>
                  {liveCartSummary.discountAmount > 0 ? `-${currency}${liveCartSummary.discountAmount.toFixed(2)}` : `${currency}0.00`}
                </span>
              </div>

              {/* Promotions Touch-Friendly Row */}
              <button
                type="button"
                onClick={() => setIsPromotionDrawerOpen(true)}
                className={`w-full min-h-[42px] px-2.5 py-1.5 rounded-xl border flex items-center justify-between transition active:scale-98 cursor-pointer ${
                  (liveCartSummary.promotionDiscountTotal || 0) > 0
                    ? "bg-emerald-50 dark:bg-emerald-950/40 border-emerald-300 dark:border-emerald-800 text-emerald-900 dark:text-emerald-200 shadow-2xs"
                    : "bg-white dark:bg-slate-900 border-[#E3E5E8] dark:border-slate-700/80 text-gray-600 dark:text-gray-300 hover:bg-gray-50"
                }`}
              >
                <div className="flex items-center gap-2">
                  <span className={`w-7 h-7 rounded-lg flex items-center justify-center shrink-0 ${
                    (liveCartSummary.promotionDiscountTotal || 0) > 0
                      ? "bg-emerald-600 text-white shadow-xs"
                      : "bg-gray-100 dark:bg-slate-800 text-gray-500 dark:text-gray-400"
                  }`}>
                    {(liveCartSummary.promotionDiscountTotal || 0) > 0 ? (
                      <IconSparkles size={16} />
                    ) : (
                      <IconTag size={15} />
                    )}
                  </span>
                  <div className="text-left">
                    <span className="text-xs font-bold block leading-tight">
                      {t('pos.promotions', 'Promotions & Coupons')}
                    </span>
                    <span className="text-[10px] text-emerald-600 dark:text-emerald-400 font-semibold block leading-tight">
                      {(liveCartSummary.promotionDiscountTotal || 0) > 0
                        ? `${liveCartSummary.appliedPromotions?.length || 0} deal(s) active on cart`
                        : '+ Tap to enter voucher code'}
                    </span>
                  </div>
                </div>

                <div className="text-right">
                  {(liveCartSummary.promotionDiscountTotal || 0) > 0 ? (
                    <span className="text-xs font-black font-mono text-emerald-600 dark:text-emerald-400">
                      -{currency}{liveCartSummary.promotionDiscountTotal.toFixed(2)}
                    </span>
                  ) : (
                    <span className="text-[11px] font-bold text-gray-400">
                      {currency}0.00
                    </span>
                  )}
                </div>
              </button>

              {/* Customer Group Discount Touch-Friendly Row */}
              {liveCartSummary.customerGroup && (
                <div
                  className={`w-full min-h-[42px] px-2.5 py-1.5 rounded-xl border flex items-center justify-between transition ${
                    (liveCartSummary.customerGroupDiscountTotal || 0) > 0 && !liveCartSummary.customerGroupDisabled
                      ? "bg-indigo-50/70 dark:bg-indigo-950/40 border-indigo-200 dark:border-indigo-800 text-indigo-950 dark:text-indigo-200 shadow-2xs"
                      : "bg-white dark:bg-slate-900 border-[#E3E5E8] dark:border-slate-700/80 text-gray-500 dark:text-gray-400"
                  }`}
                >
                  <div className="flex items-center gap-2 min-w-0">
                    <span
                      className="w-7 h-7 rounded-lg flex items-center justify-center shrink-0 font-bold text-white shadow-xs text-xs"
                      style={{ backgroundColor: liveCartSummary.customerGroup.color || '#6366F1' }}
                    >
                      <IconUsers size={16} />
                    </span>
                    <div className="text-left truncate">
                      <div className="flex items-center gap-1.5">
                        <span className="text-xs font-bold truncate text-gray-900 dark:text-gray-100">
                          {liveCartSummary.customerGroup.name}
                        </span>
                        <span className="text-[10px] px-1.5 py-0.2 rounded-full font-bold uppercase tracking-wider bg-indigo-100 dark:bg-indigo-900/60 text-indigo-700 dark:text-indigo-300">
                          {liveCartSummary.customerGroup.discount_type === 'PERCENTAGE'
                            ? `${liveCartSummary.customerGroup.discount_value}%`
                            : `${currency}${Number(liveCartSummary.customerGroup.discount_value).toFixed(2)}`}
                        </span>
                      </div>
                      <span className="text-[10px] text-gray-500 dark:text-gray-400 block leading-tight truncate">
                        {liveCartSummary.customerGroupDisabled
                          ? t('customer_groups.disabled', 'Disabled by cashier')
                          : (liveCartSummary.customerGroupDiscountTotal || 0) > 0
                            ? t('customer_groups.group_discount_applied', 'Group discount applied')
                            : (Number(liveCartSummary.customerGroup.min_order_amount) > (liveCartSummary.itemsTotal || 0))
                              ? `${t('customer_groups.min_order_amount', 'Min Spend')}: ${currency}${Number(liveCartSummary.customerGroup.min_order_amount).toFixed(2)}`
                              : t('customer_groups.not_applicable', 'No matching items')}
                      </span>
                    </div>
                  </div>

                  <div className="flex items-center gap-2 shrink-0">
                    {(liveCartSummary.customerGroupDiscountTotal || 0) > 0 && !liveCartSummary.customerGroupDisabled && (
                      <span className="text-xs font-black font-mono text-indigo-600 dark:text-indigo-400">
                        -{currency}{Number(liveCartSummary.customerGroupDiscountTotal).toFixed(2)}
                      </span>
                    )}

                    {/* Quick Cashier Toggle Button */}
                    <button
                      type="button"
                      onClick={() => {
                        playTapSound();
                        setState(prev => ({
                          ...prev,
                          customerGroupDiscountDisabled: !prev.customerGroupDiscountDisabled
                        }));
                      }}
                      className={`min-h-[30px] px-2 py-0.5 rounded-lg text-[10px] font-bold border transition active:scale-95 cursor-pointer ${
                        liveCartSummary.customerGroupDisabled
                          ? "bg-gray-100 dark:bg-slate-800 text-gray-600 dark:text-gray-300 border-gray-300 hover:bg-gray-200"
                          : "bg-indigo-100/80 dark:bg-indigo-900/50 text-indigo-700 dark:text-indigo-300 border-indigo-300 hover:bg-rose-50 hover:text-rose-600 hover:border-rose-300"
                      }`}
                      title={liveCartSummary.customerGroupDisabled ? t('customer_groups.apply_group_discount', 'Apply Discount') : t('customer_groups.remove_group_discount', 'Remove Discount')}
                    >
                      {liveCartSummary.customerGroupDisabled ? t('customer_groups.apply_group_discount', 'Apply') : t('customer_groups.remove_group_discount', 'Remove')}
                    </button>
                  </div>
                </div>
              )}

              {/* Inline Discount Adjuster */}
              {isDiscountDrawerOpen && (
                <div className="p-2 rounded-lg bg-white dark:bg-slate-900 border border-[#D4D7DC] dark:border-slate-700 space-y-1.5 animate-in fade-in zoom-in-95 duration-150">
                  <div className="flex items-center gap-1">
                    <div className="flex rounded-md overflow-hidden border border-gray-200 dark:border-slate-700 p-0.5 bg-[#F4F5F8] dark:bg-slate-800 shrink-0">
                      <button
                        type="button"
                        onClick={() => handleDiscountChange('fixed', state.discountValue)}
                        className={clsx(
                          "px-2 py-0.5 text-[10px] font-semibold rounded transition",
                          state.discountType === 'fixed' ? "bg-[#0D233A] text-white" : "text-gray-500"
                        )}
                      >
                        Fixed
                      </button>
                      <button
                        type="button"
                        onClick={() => handleDiscountChange('percentage', state.discountValue)}
                        className={clsx(
                          "px-2 py-0.5 text-[10px] font-semibold rounded transition",
                          state.discountType === 'percentage' ? "bg-[#0D233A] text-white" : "text-gray-500"
                        )}
                      >
                        %
                      </button>
                    </div>
                    <input
                      type="number"
                      min="0"
                      step="any"
                      placeholder="Amount"
                      value={state.discountValue || ''}
                      onChange={(e) => handleDiscountChange(state.discountType, e.target.value)}
                      className="flex-1 text-xs rounded-md px-2 py-1 border border-gray-300 dark:border-slate-700 bg-white dark:bg-slate-900 outline-none"
                    />
                    {state.discountValue > 0 && (
                      <button
                        type="button"
                        onClick={() => handleDiscountChange(state.discountType, 0)}
                        className="text-[10px] text-gray-400 hover:text-red-500 px-1 flex items-center"
                      >
                        <IconX size={12} stroke={iconStroke} />
                      </button>
                    )}
                  </div>
                </div>
              )}

              <div className="flex items-center justify-between text-gray-500">
                <span>{t('pos.tax_total', 'Taxes')}</span>
                <span className="font-medium text-gray-800 dark:text-slate-100">+{currency}{liveCartSummary.taxTotal.toFixed(2)}</span>
              </div>

              {state.serviceCharge && (
                <div className="flex items-center justify-between text-gray-500">
                  <span>{t('pos.service_charge_total', 'Service Charge')}</span>
                  <span className="font-medium text-gray-800 dark:text-slate-100">+{currency}{liveCartSummary.serviceChargeTotal.toFixed(2)}</span>
                </div>
              )}

              {/* Total Payable Prominent Highlight */}
              <div className="flex items-baseline justify-between pt-1.5 border-t border-[#E3E5E8] dark:border-slate-700">
                <span className="text-sm font-bold text-gray-900 dark:text-white">{t('pos.payable_total')}</span>
                <span className="text-xl font-extrabold text-[#2CA01C] tracking-tight">
                  {currency}{liveCartSummary.payableTotal.toFixed(2)}
                </span>
              </div>
            </div>

            {/* Action Buttons: Unified Single Row for High Tablet Efficiency */}
            <div className="flex items-center gap-2 pt-1 w-full">
              {/* 1. Hold Draft Button (Instant 1-Tap) */}
              <button 
                type="button"
                onClick={handleQuickHoldDraft} 
                disabled={cartItemsCount === 0}
                title={t('pos.draft', 'Hold Draft')}
                className={clsx(
                  "min-h-[46px] px-3 rounded-lg border flex items-center justify-center gap-1.5 transition active:scale-95 shadow-2xs touch-manipulation select-none shrink-0",
                  cartItemsCount === 0 
                    ? "opacity-50 cursor-not-allowed bg-white dark:bg-slate-900 border-gray-200 dark:border-slate-800 text-gray-400" 
                    : "bg-white dark:bg-slate-900 border-[#D4D7DC] dark:border-slate-700 hover:bg-gray-50 text-gray-800 dark:text-slate-200 cursor-pointer"
                )}
              >
                <IconDeviceFloppy size={16} stroke={iconStroke} /> 
                <span className="text-xs font-bold hidden xs:inline">{t('pos.draft', 'Draft')}</span>
              </button>

              {/* 2. Send to Kitchen / Place Order Button (Hidden in Prepaid Only mode) */}
              {!isPrepaidOnly && (
                <button 
                  type="button"
                  onClick={handleDirectSendToKitchen} 
                  disabled={cartItemsCount === 0 || isSendingToKitchen || isSubmittingPayment}
                  className={clsx(
                    "flex-1 min-h-[46px] px-3 rounded-lg border flex items-center justify-between gap-1 transition active:scale-95 shadow-2xs touch-manipulation cursor-pointer select-none min-w-0",
                    cartItemsCount === 0 || isSendingToKitchen || isSubmittingPayment
                      ? "opacity-50 cursor-not-allowed bg-white dark:bg-slate-900 border-gray-200 dark:border-slate-800 text-gray-400" 
                      : "bg-[#0D233A] border-[#0D233A] hover:opacity-95 text-white"
                  )}
                >
                  <span className="flex items-center gap-1.5 truncate">
                    {isSendingToKitchen ? (
                      <IconLoader2 size={16} className="animate-spin text-white shrink-0" />
                    ) : isKitchenEnabled ? (
                      <IconChefHat size={16} stroke={iconStroke} className="shrink-0" />
                    ) : (
                      <IconCheck size={16} stroke={iconStroke} className="shrink-0" />
                    )}
                    <span className="text-xs font-bold truncate">
                      {isSendingToKitchen 
                        ? (isKitchenEnabled ? t('pos.sending', 'Sending...') : t('pos.saving', 'Saving...')) 
                        : (isKitchenEnabled ? t('pos.kitchen', 'Kitchen') : t('pos.place_order', 'Place Order'))}
                    </span>
                  </span>
                  <span className="text-[10px] font-mono font-semibold px-1 py-0.5 rounded bg-white/15 text-white/80 shrink-0 hidden sm:inline">
                    F8
                  </span>
                </button>
              )}

              {/* 3. Pay & Settle / Pay & Complete Button (Hidden in Postpaid Only mode) */}
              {!isPostpaidOnly && (
                <button 
                  type="button"
                  onClick={btnShowPayAndSendToKitchenModal} 
                  disabled={cartItemsCount === 0 || isSubmittingPayment}
                  className={clsx(
                    isPrepaidOnly ? "flex-1" : "flex-[1.5] sm:flex-[1.6]",
                    "min-h-[46px] px-3.5 rounded-lg font-bold text-xs sm:text-sm text-white flex items-center justify-between gap-1 transition active:scale-[0.98] shadow-sm touch-manipulation cursor-pointer select-none min-w-0",
                    cartItemsCount === 0 || isSubmittingPayment
                      ? "opacity-50 cursor-not-allowed bg-gray-400" 
                      : "bg-[#2CA01C] hover:bg-[#248417]"
                  )}
                >
                  <div className="flex items-center gap-1.5 truncate">
                    <IconCash size={17} stroke={iconStroke} className="shrink-0" />
                    <span className="truncate">
                      {isKitchenEnabled ? t('pos.pay', 'Pay') : t('pos.pay_complete', 'Pay & Complete')}
                    </span>
                    <span className="text-[10px] font-mono font-bold px-1 py-0.2 rounded bg-white/20 text-white shrink-0 hidden sm:inline">
                      F4
                    </span>
                  </div>
                  <span className="font-mono text-xs sm:text-sm font-extrabold shrink-0 bg-white/20 px-2 py-0.5 rounded ml-1 tracking-tight">
                    {currency}{liveCartSummary.payableTotal.toFixed(2)}
                  </span>
                </button>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Tactile Bottom-Sheet / Drawer for Item Variants & Addons */}
      <POSModifierDrawer
        isOpen={isModifierDrawerOpen}
        onClose={() => {
          setIsModifierDrawerOpen(false);
          closeVariantModalSync();
        }}
        item={activeCustomizingItem}
        currency={currency}
        onAddToCart={handleAddConfiguredItemToCart}
        canPrepareMenuItem={canPrepareMenuItem}
        broadcastVariantSelection={broadcastModifierDrawerSelection}
      />

      {/* Slide-Over Payment Drawer with Built-in Touch Numpad & Quick Cash */}
      <POSPaymentDrawer
        isOpen={isPaymentDrawerOpen}
        onClose={() => {
          setIsPaymentDrawerOpen(false);
          closePaymentModalSync();
        }}
        paymentTypes={availablePaymentTypes}
        selectedPaymentType={state.selectedPaymentType}
        onSelectPaymentType={(newType) => {
          setState(prev => ({ ...prev, selectedPaymentType: newType }));
          broadcastPaymentSelection(newType);
        }}
        payableTotal={liveCartSummary.payableTotal}
        itemsTotal={liveCartSummary.itemsTotal}
        taxTotal={liveCartSummary.taxTotal}
        serviceChargeTotal={liveCartSummary.serviceChargeTotal}
        discountAmount={liveCartSummary.discountAmount}
        promotionDiscountTotal={liveCartSummary.promotionDiscountTotal}
        customerGroupDiscountTotal={liveCartSummary.customerGroupDiscountTotal}
        customerGroup={liveCartSummary.customerGroup}
        appliedPromotions={liveCartSummary.appliedPromotions}
        discountType={state.discountType}
        discountValue={state.discountValue}
        onDiscountChange={handleDiscountChange}
        currency={currency}
        exchangeRateUsdToKhr={customExchangeRate || state.storeSettings?.exchange_rate_usd_to_khr || state.storeSettings?.exchangeRateUsdToKhr || 4100}
        onUpdateExchangeRate={(newRate) => setCustomExchangeRate(newRate)}
        tenderedAmount={tenderedAmount}
        onTenderedAmountChange={setTenderedAmount}
        onPayAndComplete={btnPayAndSendToKitchen}
        isProcessing={isSubmittingPayment}
        cartItems={cartItems}
        customer={customer}
        customerType={customerType}
        diningOption={selectedDiningOption}
        tableTitle={deliveryApp ? platformLabel(deliveryApp.name, deliveryApp.ref) : roomService ? `${t('room_service.room', 'Room')} ${roomService.roomNumber}${roomService.guestName ? ` · ${roomService.guestName}` : ''}` : selectedTableTitle || (tableRef.current?.value ? storeTables?.find(t => String(t.id) === String(tableRef.current.value))?.table_title : '')}
        onOpenSplitBill={handleOpenSplitFromPOS}
      />

      {/* Advanced Bill Splitting Drawer */}
      <POSLineAdjustDrawer
        isOpen={adjustLineIndex !== null && Boolean(cartItems?.[adjustLineIndex])}
        onClose={() => setAdjustLineIndex(null)}
        mode="cart"
        currency={currency}
        line={adjustLineIndex !== null && cartItems?.[adjustLineIndex] ? {
          key: `cart-${adjustLineIndex}-${cartItems[adjustLineIndex].id}`,
          itemId: cartItems[adjustLineIndex].id,
          title: cartItems[adjustLineIndex].title,
          quantity: cartItems[adjustLineIndex].quantity,
          unitPrice: cartItems[adjustLineIndex].price,
          originalPrice: cartItems[adjustLineIndex].adjust?.original_price,
          adjustType: cartItems[adjustLineIndex].adjust?.type,
        } : null}
        onApplied={handleCartLineAdjusted}
      />

      <POSOfflineQueueDrawer
        isOpen={isQueueDrawerOpen}
        onClose={() => setIsQueueDrawerOpen(false)}
        queue={offlineQueue}
        isOnline={isOnline}
        isSyncing={isSyncingQueue}
        onSyncNow={syncOfflineQueue}
        onRetry={(id) => {
          retryQueued(id);
          syncOfflineQueue();
        }}
        onDiscard={(id) => removeFromQueue(id)}
        currency={currency}
      />

      <POSGiftCardDrawer
        isOpen={isGiftCardOpen}
        onClose={() => setIsGiftCardOpen(false)}
        paymentTypes={paymentTypes}
        customer={customerType === 'CUSTOMER' ? customer : null}
        currency={currency}
        onIssued={() => {
          // The first card creates the "Gift Card" tender: reload payment methods.
          if (!(paymentTypes || []).some((p) => Number(p.is_gift_card) === 1)) _initPOS();
          mutateRegisterStatus();
        }}
      />

      <POSComboDrawer
        isOpen={Boolean(comboItem)}
        combo={comboItem}
        onClose={() => setComboItem(null)}
        currency={currency}
        onAdd={(line) => addItemToCart(line)}
      />

      <POSOpenItemModal
        isOpen={isOpenItemOpen}
        onClose={() => setIsOpenItemOpen(false)}
        onAdd={handleAddOpenItem}
        stations={(kitchenStationsList || []).filter((s) => s.is_enabled !== 0 && s.is_enabled !== false)}
        currency={currency}
      />

      <POSSoldOutDrawer
        isOpen={soldOutDrawer.open}
        focusItemId={soldOutDrawer.itemId}
        onClose={() => setSoldOutDrawer({ open: false, itemId: null })}
        menuItems={menuItems}
        onItemsChanged={applyAvailabilityChanges}
      />

      <POSSplitBillDrawer
        isOpen={isSplitDrawerOpen}
        onClose={() => {
          setIsSplitDrawerOpen(false);
          setSplitBillOrder(null);
        }}
        order={splitBillOrder}
        currency={currency}
        paymentTypes={paymentTypes}
        onPaymentComplete={(settleResult) => {
          if (settleResult?.isFullyCompleted) {
            setState((prev) => ({
              ...prev,
              cartItems: [],
              selectedQrOrderItem: null,
              discountValue: 0,
              discountAmount: 0,
            }));
            setIsSplitDrawerOpen(false);
            setSplitBillOrder(null);
          }
        }}
        onPrintSubReceipt={handlePrintSubReceiptFromPOS}
      />

      {/* High-Impact Payment Success & Change Due Modal */}
      <POSPaymentSuccessModal
        isOpen={!!completedPaymentInfo}
        onClose={() => {
          setCompletedPaymentInfo(null);
          playTapSound();
        }}
        paymentInfo={completedPaymentInfo}
        onPrintReceipt={(payload) => triggerPrintReceipt(payload || getDetailsForReceiptPrint())}
        onPrintToken={(payload) => triggerPrintToken(payload || getDetailsForReceiptPrint())}
      />

      {/* Slide-Over Drafts Drawer */}
      <POSDraftsDrawer
        isOpen={isDraftsDrawerOpen}
        onClose={() => setIsDraftsDrawerOpen(false)}
        drafts={drafts}
        onRestoreDraft={btnSelectDraftItemToCart}
        onDeleteDraft={btnDeleteDraftItem}
        onClearAllDrafts={btnClearDrafts}
        currency={currency}
        exchangeRateUsdToKhr={customExchangeRate || state.storeSettings?.exchange_rate_usd_to_khr || state.storeSettings?.exchangeRateUsdToKhr || 4100}
        activeCartItemsCount={cartItems?.length || 0}
        onHoldCurrentAndRestore={handleHoldCurrentAndRestore}
      />

      {/* Slide-Over Promotions & Coupons Drawer */}
      <POSPromotionDrawer
        isOpen={isPromotionDrawerOpen}
        onClose={() => setIsPromotionDrawerOpen(false)}
        promotions={activePromotionsList}
        enteredCouponCode={enteredCouponCode}
        onApplyCouponCode={(code) => {
          setEnteredCouponCode(code);
          toast.success(`Coupon "${code}" applied to cart`);
        }}
        onRemoveCouponCode={() => {
          setEnteredCouponCode("");
          toast.success("Coupon code removed");
        }}
        appliedPromotions={liveCartSummary.appliedPromotions || []}
        eligiblePromotions={liveCartSummary.eligiblePromotions || []}
        totalPromotionDiscount={liveCartSummary.promotionDiscountTotal || 0}
        rawSubtotal={liveCartSummary.rawSubtotal || liveCartSummary.itemsTotal || 0}
        currency={currency}
        exchangeRateUsdToKhr={customExchangeRate || state.storeSettings?.exchange_rate_usd_to_khr || 4100}
      />

      {/* Slide-Over Customer & Loyalty Drawer */}
      <POSCustomerDrawer
        isOpen={isCustomerDrawerOpen}
        onClose={closeCustomerModalSync}
        selectedCustomer={customer}
        customerType={customerType}
        onSelectCustomer={(cust) => setCustomer(cust)}
        onClearCustomer={btnClearSearchCustomer}
        currency={currency}
        menuItems={menuItems}
        onQuickAddMenuItem={(favItem) => {
          const hasVariantsOrAddons =
            (favItem.variants && favItem.variants.length > 0) ||
            (favItem.addons && favItem.addons.length > 0);
          if (hasVariantsOrAddons) {
            closeCustomerModalSync();
            btnOpenVariantAndAddonModal(favItem.id);
          } else {
            addItemToCart({
              ...favItem,
              price: parseFloat(favItem.price),
              variant_id: null,
              variant: null,
              addons_ids: [],
              addons: [],
            });
            toast.success(`${t('pos.added', 'Added')}: ${favItem.title}`);
          }
        }}
      />

      {/* dialog: notes */}
      <dialog id="modal-notes" className="modal modal-bottom sm:modal-middle">
        <div className = "modal-box border border-restro-border-green dark:rounded-2xl">
          <div className='flex justify-between items-center'>
            <h3 className="font-bold text-lg">{t('pos.add_notes')}</h3>
            <button className = "text-restro-red p-2 rounded-full bg-restro-gray hover:bg-restro-button-hover" onClick={() => document.getElementById('modal-notes').close()}><IconX size={18} stroke={iconStroke}/></button>
          </div>

          <div className="my-4">
            <input type="hidden" ref={dialogNotesIndexRef} />
            <label htmlFor="dialogNotesText" className="mb-1 block text-gray-500 text-sm">{t('pos.notes')} <span className="text-xs text-gray-500">({t('pos.100_max_characters')})</span></label>
            <input ref={dialogNotesTextRef} type="text" name="dialogNotesText" id='dialogNotesText' className='text-sm w-full rounded-lg px-4 py-2 border border-restro-border-green dark:bg-black focus:outline-restro-border-green' placeholder={t('pos.notes_placeholder')}/>
          </div>

          <div className="modal-action">
            <form method="dialog" className='w-full'>
              {/* if there is a button in form, it will close the modal */}
              <button onClick={()=>{btnAddNotes();}} className='rounded-xl transition active:scale-95 hover:shadow-lg w-full px-4 py-3 text-white border border-restro-border-green bg-restro-green hover:bg-restro-green-button-hover'>{t('pos.save')}</button>
            </form>
          </div>
        </div>
      </dialog>
      {/* dialog: notes */}

      {/* dialog: category selection */}
      <dialog id="modal-categories" className="modal modal-bottom sm:modal-middle">
        <div className='modal-box border border-restro-border-green dark:rounded-2xl'>
          <h3 className="font-bold text-lg">{t('pos.filters')}</h3>

          <div className="my-4">
            <label htmlFor="select_category" className='mb-1 text-sm w-full border rounded-lg px-2 py-2 block text-gray-500'>{t('pos.select_category')}</label>
            <select ref={categoryFilterDropdownRef} type="text" name="select_category" id='select_category' className='text-sm w-full rounded-lg px-4 py-2 border border-restro-border-green dark:bg-black focus:outline-restro-border-green' placeholder={t('pos.select_category')} >
              <option value="all">{t('pos.all')}</option>
              {
                categories.filter((category) => category.is_enabled).map((category, index)=><option value={category.id} key={index}>{displayName(category)}</option>)
              }
            </select>
          </div>

          <div className="modal-action">
            <form method="dialog">
              {/* if there is a button in form, it will close the modal */}
              <button onClick={()=>{btnClearSelectedCategory()}} className="rounded-lg hover:bg-gray-200 transition active:scale-95 hover:shadow-lg px-4 py-3 bg-gray-200 text-gray-500">{t('pos.close')}</button>
              <button onClick={()=>{btnApplyCategoryFilter();}} className="rounded-lg hover:bg-green-800 transition active:scale-95 hover:shadow-lg px-4 py-3 bg-restro-green text-white ml-3">{t('pos.apply')}</button>
            </form>
          </div>
        </div>
      </dialog>
      {/* dialog: category selection */}

      {/* dialog: variants & addons */}
      <dialog id="modal-variants-addons" className="modal modal-bottom sm:modal-middle" onClose={() => closeVariantModalSync()}>
        <div className='modal-box border border-restro-border-green dark:rounded-2xl'>
          <div className='flex justify-between items-center'>
            <h3 className="font-bold text-lg">{t('pos.select_variant_addons')}</h3>
            <button className='text-red-500 p-2 rounded-full bg-restro-button-hover' onClick={() => { closeVariantModalSync(); document.getElementById('modal-variants-addons').close(); }}><IconX size={18} stroke={iconStroke}/></button>
          </div>
          <div className="my-8 flex gap-2">
            <div className="flex-1">
              <h3>{t('pos.variants')}</h3>
              <div className="flex flex-col gap-2 mt-2">
              {
                menuItems.find((item)=>item.id==selectedItemId)?.variants?.map((variant, index)=>{
                  const {id, item_id, title, price} = variant;

                  const fullItem = state.menuItems.find(item => item.id == selectedItemId);

                  const variantRecipeItems = fullItem.recipeItems?.filter(
                    r => r.variant_id === id && r.addon_id === 0
                  );

                  const isLowStock = variantRecipeItems?.some(
                    (r) => parseFloat(r.current_quantity) <= parseFloat(r.min_quantity_threshold)
                  );

                  const quantitiesPossible = variantRecipeItems?.map(r => {
                    const currentQty = parseFloat(r.current_quantity || "0");
                    const requiredQty = parseFloat(r.recipe_quantity || "1");
                    return Math.floor(currentQty / requiredQty);
                  });

                  const minItemsCanBeMade = quantitiesPossible?.length > 0
                    ? Math.min(...quantitiesPossible)
                    : null;

                  return (
                  <label key={index} className='cursor-pointer label justify-start gap-2'>
                    <input type="radio" className='radio' name="variants" id="" value={id} defaultChecked={index==0} onChange={() => broadcastVariantSelection()} />
                    <div>
                    <span className="label-text">{title} - {currency}{price}</span>
                    {isLowStock && (
                        <div className="mt-1 bg-yellow-100 text-yellow-800 text-[10px] font-medium px-1 py-[1px] z-10 w-full flex flex-col items-center gap-[2px] rounded-md">
                          <div className="flex items-center gap-1">
                            <IconAlertTriangleFilled size={12} />
                            <span>{t('inventory.low_stock')} - {minItemsCanBeMade} {t('inventory.qty')}</span>
                          </div>
                        </div>
                      )}
                    </div>
                  </label>
                )})
              }
              </div>
            </div>
            <div className="flex-1">
              <h3>{t('pos.addons')}</h3>
              <div className="flex flex-col gap-2 mt-2">
              {
                state.menuItems.find((item)=>item.id==selectedItemId)?.addons?.map((addon, index)=>{
                  const {id, item_id, title, price} = addon;

                  const fullItem = menuItems.find(item => item.id == selectedItemId);

                  const addonRecipeItems = fullItem.recipeItems?.filter(
                    (r) => r.addon_id === id && r.variant_id === 0
                  );

                  const quantitiesPossible = addonRecipeItems?.map(r => {
                    const currentQty = parseFloat(r.current_quantity || "0");
                    const requiredQty = parseFloat(r.recipe_quantity || "1");
                    return Math.floor(currentQty / requiredQty);
                  });

                  const minItemsCanBeMade = quantitiesPossible?.length > 0
                    ? Math.min(...quantitiesPossible)
                    : null;

                  const isLowStock = addonRecipeItems?.some(
                    (r) => parseFloat(r.current_quantity) <= parseFloat(r.min_quantity_threshold)
                  );

                  return (
                  <label key={index} className='cursor-pointer label justify-start gap-2'>
                    <input type="checkbox" name="addons" id="" className='checkbox  checkbox-sm' value={id} onChange={() => broadcastVariantSelection()} />
                    <div>
                    <span className="label-text">{title} (+{currency}{price})</span>
                    {isLowStock && (
                      <div className="mt-1 bg-yellow-100 text-yellow-800 text-[10px] font-medium px-1 py-[1px] z-10 w-full flex flex-col items-center gap-[2px] rounded-md">
                        <div className="flex items-center gap-1">
                          <IconAlertTriangleFilled size={12} />
                          <span>{t('inventory.low_stock')} - {minItemsCanBeMade} {t('inventory.qty')}</span>
                        </div>
                      </div>
                    )}
                    </div>
                  </label>
                )})
              }
              </div>
            </div>
          </div>

          <div className="modal-action">
            <form method="dialog" className="w-full flex gap-2">
              {/* if there is a button in form, it will close the modal */}
              <button onClick={()=>{btnAddMenuItemToCartWithVariantsAndAddon()}} className='transition active:scale-95 hover:shadow-lg w-full px-4 py-3 text-white rounded-xl border border-restro-border-green bg-restro-green hover:bg-restro-green-button-hover'>{t('pos.add')}</button>
            </form>
          </div>
        </div>
      </dialog>
      {/* dialog: variants & addons */}

      {/* dialog: save draft (deprecated in favor of 1-tap direct hold) */}

      {/* dialog: drafts list (replaced by Slide-Over POSDraftsDrawer) */}
      {/* dialog: drafts list */}

      <DialogAddCustomer defaultValue={state.addCustomerDefaultValue} onSuccess={(phone, name)=>{
        setCustomer({value: phone, label: `${name} - (${phone})`})
        document.getElementById("modal-search-customer").close();
      }} />

      {/* dialog: search customer */}
      <dialog id="modal-search-customer" className="modal modal-bottom sm:modal-middle">
      <div className='modal-box border border-restro-border-green dark:rounded-2xl h-96'>
          <div className="flex items-center justify-between">

            <h3 className="font-bold text-lg">{t('pos.search_customer')}</h3>
            <form method="dialog">
              <button onClick={btnClearSearchCustomer} className='btn btn-circle btn-sm text-restro-text border-none bg-restro-gray hover:bg-restro-button-hover'><IconRotate size={18} stroke={iconStroke}/></button>
              <button className='ml-2 btn btn-circle btn-sm text-red-500 border-none bg-restro-gray hover:bg-restro-button-hover'><IconX size={18} stroke={iconStroke}/></button>
            </form>
          </div>

          <div className="my-4 flex items-end gap-2">
            <div className='flex-1'>
              <label htmlFor="searchCustomerRef" className="mb-1 block text-gray-500 text-sm">{t('pos.search_customer')}</label>
              {/* <input ref={searchCustomerRef} type="search" name="searchCustomerRef" id='searchCustomerRef' className="text-sm w-full border rounded-lg px-4 py-2 bg-gray-50 outline-restro-border-green-light" placeholder="Enter Customer Phone here..." /> */}
              <AsyncCreatableSelect
                menuPlacement='auto'
                loadOptions={searchCustomersAsync}
                isClearable
                noOptionsMessage={(v)=>{return t('pos.type_to_find')}}
                onChange={(v)=>{
                  setCustomer(v);
                }}
                onCreateOption={(inputValue)=>{
                  setState({
                    ...state,
                    addCustomerDefaultValue: inputValue,
                  })
                  document.getElementById("modal-add-customer").showModal();
                }}
                styles={{
                  control: (base) => ({
                    ...base,
                    backgroundColor: theme === "black" ? "" : "",
                    borderRadius: "0.5rem",
                    borderColor: theme === "black" ? "#232323" : "#f3f4f6",
                    height: 40,
                    boxShadow: "none",
                    color: theme === "black" ? "#ffffff" : "#111827", // text color
                    "&:hover": {
                      borderColor: theme === "black" ? "#23233" : "#9ca3af",
                    },
                  }),
                  menu: (base) => ({
                    ...base,
                    borderRadius: "0.5rem",
                  }),
                  menuList: (base) => ({
                    ...base,
                    maxHeight: 150,
                    overflowY: "auto",
                    borderRadius: "0.5rem",
                    backgroundColor: theme === "black" ? "#232323" : "white",
                  }),
                  option: (base, state) => ({
                    ...base,
                    backgroundColor: state.isFocused
                      ? theme === "black"
                        ? "#292929"
                        : "#e5e7eb"
                      : theme === "black"
                        ? "#232323"
                        : "white",
                    color: theme === "black" ? "#f9fafb" : "#111827",
                    "&:active": {
                      backgroundColor: theme === "black" ? "#6b7280" : "#d1d5db",
                    },
                  }),
                  indicatorSeparator: (base) => ({
                    ...base,
                    backgroundColor: theme === "black" ? "#ffffff" : "#d1d5db", // divider color based on theme
                  }),
                }}
              />
            </div>
          </div>
        </div>
      </dialog>
      {/* dialog: search customer */}

      {/* dialog: send to kitchen summary (deprecated in favor of 1-tap direct send) */}

      {/* dialog: collect payment & send to kitchen summary */}
      <dialog id="modal-pay-and-send-kitchen-summary" className="modal modal-bottom sm:modal-middle">
        <div className='modal-box border border-restro-border-green dark:rounded-2xl max-h-[88vh] overflow-y-auto scrollbar-thin'>
          <div className="flex items-center justify-between sticky top-0 bg-background z-10 pb-2 border-b border-restro-border-green/40">
            <h3 className="font-bold text-base md:text-lg text-restro-text">{t('pos.collect_payment_send_order_to_kitchen')}</h3>
            <form method='dialog'>
              <button onClick={closePaymentModalSync} className='text-red-500 p-1.5 rounded-full bg-restro-gray hover:bg-restro-button-hover'>
                <IconX size={18} stroke={iconStroke} />
              </button>
            </form>
          </div>

          <div className="my-4 space-y-3">
            {/* Total Payable Banner Card */}
            <div className="rounded-2xl border border-restro-border-green overflow-hidden bg-restro-gray/60">
              <button
                type="button"
                onClick={() => setIsPaySummaryExpanded(v => !v)}
                className="w-full flex items-center justify-between px-4 py-3"
              >
                <span className="flex items-center gap-1.5 text-base font-bold text-restro-text">
                  {t('pos.payable_total')}
                  <IconChevronUp size={16} stroke={iconStroke} className={clsx("transition-transform text-gray-400", !isPaySummaryExpanded && "rotate-180")} />
                </span>
                <span className="text-xl font-extrabold text-restro-green">{currency}{state.payableTotal.toFixed(2)}</span>
              </button>

              {isPaySummaryExpanded && (
                <div className="px-4 pb-3 pt-1 space-y-1.5 border-t border-restro-border-green/40 text-xs">
                  {[
                    { label: t('pos.items_net_total'), value: state.itemsTotal },
                    { label: t('pos.discount_total', 'Discount Total'), value: state.discountAmount || 0, prefix: "-" },
                    { label: t('pos.tax_total'), value: state.taxTotal, prefix: "+" },
                    { label: t('pos.service_charge_total'), value: state.serviceChargeTotal, prefix: "+" },
                  ].map(({ label, value, prefix = "" }, index) => (
                    <div key={index} className='flex items-center justify-between text-gray-500'>
                      <p>{label}</p>
                      <p className="font-semibold text-restro-text">{value > 0 ? prefix : ""}{currency}{value.toFixed(2)}</p>
                    </div>
                  ))}
                </div>
              )}
            </div>

            {/* Payment Method Selector Grid */}
            <div className="space-y-1.5">
              <label className="text-xs font-bold text-restro-text uppercase tracking-wider block">
                {t('orders.select_payment_method', 'Payment Method')}
              </label>
              <div className="grid gap-2 grid-cols-2 sm:grid-cols-3">
                {paymentTypes.map((paymentType, i) => {
                  const uniqueId = `icon-${paymentType?.id}`;
                  const isSelected = state?.selectedPaymentType == paymentType?.id;
                  return (
                    <label key={i} className='cursor-pointer'>
                      <input
                        checked={isSelected}
                        onChange={e => {
                          const newSelected = e.target.value;
                          setState({
                            ...state,
                            selectedPaymentType: newSelected,
                          });
                          broadcastPaymentSelection(newSelected);
                        }} 
                        type="radio" 
                        name="payment_type" 
                        id={uniqueId} 
                        value={paymentType?.id} 
                        className='peer hidden' 
                      />
                      <div className={clsx(
                        "border rounded-xl flex items-center justify-center gap-1.5 flex-col px-3 py-2.5 transition relative shadow-xs",
                        isSelected
                          ? "border-restro-green bg-emerald-500/10 text-restro-green font-bold ring-2 ring-restro-green"
                          : "border-restro-border-green hover:bg-restro-button-hover text-restro-text bg-background"
                      )}>
                        {isSelected && (
                          <div className="absolute top-1.5 right-1.5 w-3.5 h-3.5 rounded-full bg-restro-green text-white flex items-center justify-center shadow">
                            <IconCheck size={10} stroke={3} />
                          </div>
                        )}
                        {paymentType?.icon ? <div className="text-xl">{PAYMENT_ICONS[paymentType?.icon]}</div> : null}
                        <p className='text-xs font-semibold text-center truncate w-full'>{paymentType.title}</p>
                      </div>
                    </label>
                  );
                })}
              </div>
            </div>

            {/* Fast Cash Presets & Tendered Amount */}
            <div className="p-3 rounded-2xl border border-restro-border-green bg-restro-gray/50 space-y-2">
              <div className="flex items-center justify-between">
                <label className="text-xs font-bold text-restro-text uppercase tracking-wider">
                  {t('pos.cash_tendered', 'Cash Tendered')}
                </label>
                {tenderedAmount && (
                  <button 
                    type="button" 
                    onClick={() => setTenderedAmount('')}
                    className="text-[11px] text-gray-400 hover:text-restro-text font-medium"
                  >
                    {t('pos.clear', 'Clear')}
                  </button>
                )}
              </div>

              {/* Quick Cash Presets */}
              <div className="flex flex-wrap gap-1.5">
                <button
                  type="button"
                  onClick={() => setTenderedAmount(state.payableTotal.toFixed(2))}
                  className={clsx(
                    "px-2.5 py-1 text-xs font-semibold rounded-lg border transition active:scale-95 shadow-xs",
                    parseFloat(tenderedAmount) === state.payableTotal
                      ? "bg-restro-green text-white border-restro-green"
                      : "bg-background border-restro-border-green text-restro-text hover:bg-restro-button-hover"
                  )}
                >
                  Exact ({currency}{state.payableTotal.toFixed(2)})
                </button>
                {[10, 20, 50, 100].map((step) => {
                  const targetVal = Math.ceil((state.payableTotal + 0.01) / step) * step;
                  if (targetVal <= state.payableTotal) return null;
                  return (
                    <button
                      key={step}
                      type="button"
                      onClick={() => setTenderedAmount(targetVal.toFixed(2))}
                      className={clsx(
                        "px-2.5 py-1 text-xs font-semibold rounded-lg border transition active:scale-95 shadow-xs",
                        parseFloat(tenderedAmount) === targetVal
                          ? "bg-restro-green text-white border-restro-green"
                          : "bg-background border-restro-border-green text-restro-text hover:bg-restro-button-hover"
                      )}
                    >
                      {currency}{targetVal}
                    </button>
                  );
                })}
              </div>

              {/* Input field + Change calculation */}
              <div className="flex items-center gap-2">
                <div className="relative flex-1">
                  <span className="absolute left-3 top-1/2 -translate-y-1/2 text-xs font-bold text-gray-400">
                    {currency}
                  </span>
                  <input
                    type="number"
                    min="0"
                    step="any"
                    placeholder="Enter tendered amount"
                    value={tenderedAmount}
                    onChange={(e) => setTenderedAmount(e.target.value)}
                    className="w-full pl-7 pr-3 py-1.5 text-sm font-semibold rounded-xl border border-restro-border-green bg-background text-restro-text focus:outline-restro-green"
                  />
                </div>

                {/* Change or remaining indicator */}
                {parseFloat(tenderedAmount) > 0 && (
                  <div className={clsx(
                    "px-3 py-1 rounded-xl border flex flex-col items-end shrink-0 shadow-xs",
                    parseFloat(tenderedAmount) >= state.payableTotal
                      ? "bg-emerald-500/10 border-emerald-500/30 text-emerald-600 dark:text-emerald-400"
                      : "bg-amber-500/10 border-amber-500/30 text-amber-600"
                  )}>
                    <span className="text-[10px] font-bold uppercase tracking-wider leading-none">
                      {parseFloat(tenderedAmount) >= state.payableTotal ? t('pos.change_due', 'Change Due') : t('pos.due', 'Remaining')}
                    </span>
                    <span className="text-sm font-extrabold mt-0.5">
                      {currency}{Math.abs(parseFloat(tenderedAmount) - state.payableTotal).toFixed(2)}
                    </span>
                  </div>
                )}
              </div>
            </div>

            {/* Apply Discount Control */}
            <div className="p-2.5 rounded-xl border border-restro-border-green bg-restro-gray/40">
              <label className="text-xs font-semibold text-gray-500 block mb-1.5">
                {t('pos.apply_discount', 'Apply Discount')}
              </label>
              <div className="flex items-center gap-2">
                <div className="flex rounded-lg overflow-hidden border border-restro-border-green p-0.5 bg-background shrink-0">
                  <button
                    type="button"
                    onClick={() => handleDiscountChange('fixed', state.discountValue)}
                    className={clsx(
                      "px-2.5 py-1 text-xs font-medium rounded-md transition",
                      state.discountType === 'fixed'
                        ? "bg-restro-green text-white font-semibold shadow-xs"
                        : "text-restro-text hover:bg-restro-button-hover"
                    )}
                  >
                    Fixed
                  </button>
                  <button
                    type="button"
                    onClick={() => handleDiscountChange('percentage', state.discountValue)}
                    className={clsx(
                      "px-2.5 py-1 text-xs font-medium rounded-md transition",
                      state.discountType === 'percentage'
                        ? "bg-restro-green text-white font-semibold shadow-xs"
                        : "text-restro-text hover:bg-restro-button-hover"
                    )}
                  >
                    %
                  </button>
                </div>

                <div className="flex-1 relative">
                  <input
                    type="number"
                    min="0"
                    max={state.discountType === 'percentage' ? 100 : state.itemsTotal}
                    step="any"
                    placeholder={state.discountType === 'percentage' ? 'e.g. 10' : 'e.g. 50'}
                    value={state.discountValue || ''}
                    onChange={(e) => handleDiscountChange(state.discountType, e.target.value)}
                    className="w-full text-xs rounded-lg px-3 py-1.5 border border-restro-border-green bg-background focus:outline-restro-green"
                  />
                </div>
              </div>
            </div>
          </div>

          {/* Dialog Action Buttons */}
          <div className="modal-action sticky bottom-0 bg-background pt-2 border-t border-restro-border-green/40 w-full">
            <button 
              onClick={() => btnPayAndSendToKitchen()} 
              className='w-full py-3 px-4 rounded-xl text-white font-bold text-sm bg-restro-green hover:bg-restro-green-button-hover transition active:scale-[0.98] shadow-md shadow-emerald-600/20 flex items-center justify-between'
            >
              <span className="flex items-center gap-2">
                <IconCash size={18} stroke={iconStroke} />
                <span>{t('pos.collect_payment_send_to_kitchen')}</span>
              </span>
              <span className="bg-white/20 px-2 py-0.5 rounded-lg text-sm font-extrabold">
                {currency}{state.payableTotal.toFixed(2)}
              </span>
            </button>
          </div>
        </div>
      </dialog>
      {/* dialog: collect payment & send to kitchen summary */}

      {/* dialog: print-token */}
      <dialog id="modal-print-token" className="modal modal-bottom sm:modal-middle">
        <div className='modal-box border border-restro-border-green dark:rounded-2xl'>
          <h3 className="font-bold text-lg text-center">{t('pos.order_sent_to_kitchen')}</h3>

          <div className="my-8 mx-auto w-fit">
            <div className="flex items-center gap-2">
              <div className="w-12 h-12 flex items-center justify-center bg-restro-green text-white rounded-full">
                <IconCheck stroke={iconStroke} size={32} />
              </div>
              <p className="font-bold text-5xl">#{state?.tokenNo}</p>
            </div>

            <p className="text-sm mt-4 text-center">{t('pos.order_id')}: {state?.orderId}</p>
          </div>

          <div className="modal-action justify-center">
            <form method="dialog">
              {/* if there is a button in form, it will close the modal */}
              <button className='btn transition active:scale-95 hover:shadow-lg px-4 py-3 flex-1 items-center justify-center align-center rounded-xl border border-restro-border-green bg-restro-card-bg hover:bg-restro-button-hover text-restro-text'>{t('pos.close')}</button>
              <button onClick={btnPrintTokenOnly}className='rounded-xl transition active:scale-95 hover:shadow-lg px-4 py-3 text-white ml-3 border border-restro-border-green bg-restro-green hover:bg-restro-green-button-hover'>{t('pos.print_token')}</button>
            </form>
          </div>
        </div>
      </dialog>
      {/* dialog: print-token */}

      {/* Slide-Over QR Menu Orders Drawer */}
      <POSQROrdersDrawer
        isOpen={isQrOrdersDrawerOpen}
        onClose={() => setIsQrOrdersDrawerOpen(false)}
        qrOrders={state.qrOrders || []}
        onApproveOrder={btnApproveQROrder}
        onApproveAllOrders={btnApproveAllQROrders}
        onEditOrderInCart={btnSelectQROrder}
        onRejectOrder={btnCancelQROrder}
        onRejectAllOrders={btnClearQROrders}
        currency={currency}
        exchangeRateUsdToKhr={
          customExchangeRate ||
          state.storeSettings?.exchange_rate_usd_to_khr ||
          state.storeSettings?.exchangeRateUsdToKhr ||
          4100
        }
        activeCartItemsCount={cartItems?.length || 0}
      />
      {/* dialog: dual screen pairing */}
      <dialog id="modal-dual-screen" className="modal modal-bottom sm:modal-middle">
        <div className="modal-box border border-restro-border-green dark:rounded-2xl max-w-lg">
          <div className="flex justify-between items-center mb-4">
            <h3 className="font-bold text-lg flex items-center gap-2">
              <IconScreenShare size={22} stroke={iconStroke} className="text-restro-green" />
              {t('pos.dual_screen_display', 'Dual Screen Customer Display')}
            </h3>
            <button className="text-restro-red p-2 rounded-full bg-restro-gray hover:bg-restro-button-hover" onClick={() => document.getElementById('modal-dual-screen').close()}>
              <IconX size={18} stroke={iconStroke} />
            </button>
          </div>

          {(() => {
            const dialogState = getDialogState();

            if (dialogState.mode === 'ACTIVE') {
              return (
                <div className="flex flex-col gap-4">
                  <div className="flex items-center justify-between p-3 rounded-xl bg-restro-green/10 border border-restro-green/30">
                    <div className="flex items-center gap-2">
                      <div className="w-2.5 h-2.5 rounded-full bg-restro-green animate-pulse" />
                      <span className="font-bold text-sm text-restro-text">
                        Active Counter: <span className="text-restro-green font-extrabold">{dialogState.activeCounter}</span>
                      </span>
                    </div>
                    <span className="text-xs px-2.5 py-0.5 rounded-full bg-restro-green text-white font-semibold shadow-2xs">Paired</span>
                  </div>

                  <p className="text-xs text-gray-500">
                    {t('pos.dual_screen_desc', 'Open this link on a second monitor or tablet facing the customer to display live order items.')}
                  </p>

                  <div className="flex items-center gap-2 p-2 rounded-xl bg-restro-gray border border-restro-border-green">
                    <input
                      type="text"
                      readOnly
                      value={dualScreenUrl || dialogState.data?.url || ''}
                      className="w-full bg-transparent text-sm font-mono outline-none px-2 text-restro-text"
                    />
                    <button
                      onClick={() => {
                        const targetUrl = dualScreenUrl || dialogState.data?.url;
                        if (targetUrl) {
                          navigator.clipboard.writeText(targetUrl);
                          toast.success(t('pos.link_copied', 'Link copied to clipboard!'));
                        }
                      }}
                      className="px-3 py-1.5 text-xs font-semibold rounded-lg bg-restro-green text-white hover:bg-restro-green-button-hover transition active:scale-95 flex-shrink-0"
                    >
                      {t('pos.copy', 'Copy')}
                    </button>
                  </div>

                  <div className="flex items-center justify-between pt-2 border-t border-restro-border-green/40">
                    <button
                      onClick={() => handleDeleteCounter(dialogState.activeCounter)}
                      className="px-3 py-2 text-xs font-semibold text-red-500 hover:bg-red-50 dark:hover:bg-red-950/30 rounded-xl transition flex items-center gap-1.5"
                    >
                      <IconTrash size={16} />
                      {t('pos.reset_counter', 'Delete / Unpair Counter')}
                    </button>

                    <button
                      onClick={() => {
                        const targetUrl = dualScreenUrl || dialogState.data?.url;
                        if (targetUrl) {
                          window.open(targetUrl, '_blank');
                        }
                      }}
                      className="rounded-xl transition active:scale-95 px-4 py-2.5 text-white border border-restro-border-green bg-restro-green hover:bg-restro-green-button-hover text-sm font-semibold flex items-center gap-2 shadow-sm"
                    >
                      <IconScreenShare size={18} stroke={iconStroke} />
                      {t('pos.open_display', 'Open Display Screen')}
                    </button>
                  </div>
                </div>
              );
            }

            if (dialogState.mode === 'PICKER') {
              return (
                <div className="flex flex-col gap-4">
                  <p className="text-xs text-gray-500">
                    {t('pos.picker_desc', 'Select an existing counter to pair this tab, or create a new counter below.')}
                  </p>

                  {/* List of Existing Counters */}
                  <div className="flex flex-col gap-2 max-h-48 overflow-y-auto pr-1 scrollbar-thin">
                    {Object.entries(dialogState.catalog).map(([counterName, data]) => (
                      <div key={counterName} className="flex items-center justify-between p-3 rounded-xl border border-restro-border-green bg-restro-gray/30">
                        <div className="flex flex-col">
                          <span className="font-bold text-sm text-restro-text">{counterName}</span>
                          <span className="text-[10px] text-gray-400">Created: {new Date(data.createdAt).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}</span>
                        </div>
                        <div className="flex items-center gap-2">
                          <button
                            onClick={() => handleJoinCounter(counterName)}
                            className="px-3.5 py-1.5 text-xs font-semibold rounded-xl bg-restro-green text-white hover:bg-restro-green-button-hover transition active:scale-95 shadow-2xs"
                          >
                            {t('pos.join', 'Join')}
                          </button>
                          <button
                            onClick={() => handleDeleteCounter(counterName)}
                            className="p-1.5 text-red-500 hover:bg-red-100 dark:hover:bg-red-950/30 rounded-lg transition"
                            title="Delete counter"
                          >
                            <IconTrash size={16} />
                          </button>
                        </div>
                      </div>
                    ))}
                  </div>

                  {/* Create New Counter Section below Join list */}
                  <div className="pt-3 border-t border-restro-border-green flex flex-col gap-2">
                    <span className="text-xs font-semibold text-gray-500 uppercase tracking-wider">
                      {t('pos.create_new_counter', 'Or Create New Counter')}
                    </span>
                    <div className="flex flex-col gap-1">
                      <div className="flex items-center gap-2">
                        <input
                          type="text"
                          placeholder={t('pos.counter_name_placeholder', 'e.g. Counter 2')}
                          value={newCounterInput}
                          onChange={(e) => setNewCounterInput(e.target.value)}
                          className={clsx(
                            "flex-1 px-3.5 py-2 text-sm rounded-xl border bg-background outline-none transition-all",
                            isCounterNameDuplicate(newCounterInput)
                              ? "border-red-500 text-red-600 focus:ring-2 focus:ring-red-500/30"
                              : "border-restro-border-green focus:ring-2 focus:ring-restro-green/40"
                          )}
                        />
                        <button
                          disabled={isCounterNameDuplicate(newCounterInput)}
                          onClick={() => handleCreateCounter()}
                          className={clsx(
                            "px-4 py-2 text-xs font-semibold rounded-xl text-white transition active:scale-95 flex-shrink-0 shadow-2xs",
                            isCounterNameDuplicate(newCounterInput)
                              ? "bg-gray-400 cursor-not-allowed opacity-60"
                              : "bg-restro-green hover:bg-restro-green-button-hover"
                          )}
                        >
                          {t('pos.create_and_pair', 'Create & Pair')}
                        </button>
                      </div>
                      {isCounterNameDuplicate(newCounterInput) && (
                        <p className="text-xs text-red-500 font-semibold px-1">
                          {t('pos.counter_name_exists', 'Counter name already exists!')}
                        </p>
                      )}
                    </div>
                  </div>
                </div>
              );
            }

            // Mode 3: FRESH
            const isDuplicateFresh = isCounterNameDuplicate(newCounterInput);
            return (
              <div className="flex flex-col gap-4">
                <p className="text-xs text-gray-500">
                  {t('pos.fresh_desc', 'No dual screen room available. Enter a counter name to pair your Customer Display.')}
                </p>

                <div className="flex flex-col gap-1.5">
                  <label className="text-xs font-semibold text-gray-500">
                    {t('pos.counter_name', 'Counter Name')}
                  </label>
                  <input
                    type="text"
                    placeholder={t('pos.counter_name_placeholder', 'e.g. Counter 1')}
                    value={newCounterInput}
                    onChange={(e) => setNewCounterInput(e.target.value)}
                    className={clsx(
                      "w-full px-3.5 py-2.5 text-sm rounded-xl border bg-background outline-none transition-all",
                      isDuplicateFresh
                        ? "border-red-500 text-red-600 focus:ring-2 focus:ring-red-500/30"
                        : "border-restro-border-green focus:ring-2 focus:ring-restro-green/40"
                    )}
                  />
                  {isDuplicateFresh && (
                    <p className="text-xs text-red-500 font-semibold px-1">
                      {t('pos.counter_name_exists', 'Counter name already exists!')}
                    </p>
                  )}
                </div>

                <div className="modal-action flex gap-2 justify-end pt-2">
                  <button
                    disabled={isDuplicateFresh}
                    onClick={() => handleCreateCounter()}
                    className={clsx(
                      "rounded-xl transition active:scale-95 px-5 py-2.5 text-white border border-restro-border-green text-sm font-semibold flex items-center gap-2 shadow-sm",
                      isDuplicateFresh
                        ? "bg-gray-400 cursor-not-allowed opacity-60"
                        : "bg-restro-green hover:bg-restro-green-button-hover"
                    )}
                  >
                    <IconScreenShare size={18} stroke={iconStroke} />
                    {t('pos.create_and_pair', 'Create Counter & Pair')}
                  </button>
                </div>
              </div>
            );
          })()}
        </div>
      </dialog>
      {/* dialog: dual screen pairing */}

      <DeleteModal
        isOpen={Boolean(posDeleteModalConfig)}
        onClose={() => setPosDeleteModalConfig(null)}
        onConfirm={posDeleteModalConfig?.onConfirm}
        title={posDeleteModalConfig?.title}
        description={posDeleteModalConfig?.description}
      />

      {/* Delivery app (Grab, Foodpanda, ...) picker */}
      <DeliveryAppPickerModal
        isOpen={isAppPickerOpen}
        platforms={deliveryPlatforms || []}
        selected={deliveryApp}
        onClose={() => setIsAppPickerOpen(false)}
        onConfirm={(app) => {
          setDeliveryApp(app);
          setIsAppPickerOpen(false);
          setSelectedDiningOption('deliveryapp');
          if (diningOptionRef.current) diningOptionRef.current.value = 'deliveryapp';
          if (tableRef.current) tableRef.current.value = '';
          setSelectedTableTitle('');
          if (roomService) setRoomService(null);
          broadcastOrderMeta && broadcastOrderMeta(undefined, 'deliveryapp', '');
          toast.success(app.markup > 0
            ? t('delivery_apps.selected_markup', '{{name}} prices (+{{n}}%)', { name: app.name, n: app.markup })
            : t('delivery_apps.selected', '{{name}} order', { name: app.name }));
        }}
      />

      {/* Hotel Room Service: guest room picker */}
      <RoomPickerModal
        isOpen={isRoomPickerOpen}
        onClose={() => setIsRoomPickerOpen(false)}
        selectedRoom={roomService}
        onConfirm={(room) => {
          setRoomService(room);
          setIsRoomPickerOpen(false);
          setSelectedDiningOption('roomservice');
          if (diningOptionRef.current) diningOptionRef.current.value = 'roomservice';
          if (tableRef.current) tableRef.current.value = '';
          setSelectedTableTitle('');
          broadcastOrderMeta && broadcastOrderMeta(undefined, 'roomservice', '');
          toast.success(t('room_service.room_selected', 'Room {{room}} · {{guest}}', { room: room.roomNumber, guest: room.guestName || '' }));
        }}
      />

      {/* Visual Table Picker Modal */}
      <TablePickerModal
        isOpen={isTablePickerOpen}
        onClose={() => setIsTablePickerOpen(false)}
        selectedTableId={tableRef.current?.value}
        currency={storeSettings?.currency || currency}
        onSelectTable={(tbl) => {
          if (tableRef.current) {
            tableRef.current.value = tbl.id;
          }
          if (diningOptionRef.current && (!diningOptionRef.current.value || diningOptionRef.current.value !== 'dinein')) {
            diningOptionRef.current.value = 'dinein';
          }
          setSelectedTableTitle(tbl.table_title);
          broadcastOrderMeta && broadcastOrderMeta(undefined, 'dinein', tbl.id);
          toast.success(`${t('tables.selected_table', 'Selected')}: ${tbl.table_title}`);
        }}
      />
    </Page>
  )
}
