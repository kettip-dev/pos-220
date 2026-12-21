import React, { useState, useEffect, useContext, useMemo, useCallback } from "react";
import { useTranslation } from "react-i18next";
import { useNavigate } from "react-router-dom";
import toast from "react-hot-toast";
import Page from "../components/Page";
import { SocketContext } from "../contexts/SocketContext";
import { getUserDetailsInLocalStorage } from "../helpers/UserDetails";
import {
  useStoreTablesLiveStatus,
  saveStoreTablesLayout,
  uploadFloorPlanImage,
  deleteFloorPlanImage,
  addNewStoreTable,
  updateStoreTable,
  deleteTable,
  useStoreSettings,
  usePaymentTypes,
  usePrintSettings,
} from "../controllers/settings.controller";
import { useReservations } from "../controllers/reservations.controller";
import {
  getCompleteOrderPaymentSummary,
  updateKitchenOrderItemStatus,
  updateOrderCustomer,
  mergeTables,
  unlinkTables,
} from "../controllers/orders.controller";
import FloorPlanCanvas from "../components/tables/FloorPlanCanvas";
import TableDetailsModal from "../components/tables/TableDetailsModal";
import AddEditTableModal from "../components/tables/AddEditTableModal";
import AllTablesCardsModal from "../components/tables/AllTablesCardsModal";
import TablePayModal from "../components/tables/TablePayModal";
import TableCustomerModal from "../components/tables/TableCustomerModal";
import MoveTableModal from "../components/tables/MoveTableModal";
import MoveItemModal from "../components/tables/MoveItemModal";
import POSSplitBillDrawer from "../components/pos/POSSplitBillDrawer";
import MergeTableModal from "../components/tables/MergeTableModal";
import { triggerPrintReceipt, triggerPrintToken } from "../helpers/ReceiptHelper";
import POSLineAdjustDrawer from "../components/pos/POSLineAdjustDrawer";
import { fireOrderItems } from "../controllers/pos.controller";
import { CURRENCIES } from "../config/currencies.config";
import BindoTopBar from "../components/tables/BindoTopBar";
import BindoBottomBar from "../components/tables/BindoBottomBar";
import BindoActionDrawer from "../components/tables/BindoActionDrawer";
import { getTableBindoStatus } from "../components/tables/BindoTableNode";
import { generateDuplicateTableTitle } from "../helpers/TableHelper";
import TableGridView from "../components/tables/TableGridView";
import useConfirm from "../hooks/useConfirm";
import { getTableOrderIds } from "../helpers/TableOrderHelper";

export default function TablesPage() {
  const { t } = useTranslation();
  const [confirm, ConfirmDialog] = useConfirm();
  const navigate = useNavigate();
  const user = getUserDetailsInLocalStorage();
  const { socket, isSocketConnected } = useContext(SocketContext);

  // Live tables data
  const { data: storeData, isLoading, mutate } = useStoreTablesLiveStatus();
  const { data: storeSettings } = useStoreSettings();
  const { data: reservationsData } = useReservations({ type: "today" });
  const { data: paymentTypesData } = usePaymentTypes();
  const { data: printSettingsData } = usePrintSettings();

  const paymentTypes = Array.isArray(paymentTypesData) ? paymentTypesData : paymentTypesData?.paymentTypes || [];
  const currency = storeSettings?.currency || "$";
  const rawTables = storeData?.tables || [];
  const rawLayouts = storeData?.layouts || [];
  const todayReservations = reservationsData?.reservations || [];

  // Floors / Zones derived strictly from existing tables and layouts
  const zones = useMemo(() => {
    const set = new Set();
    rawTables.forEach((tbl) => {
      if (tbl.floor !== undefined && tbl.floor !== null && String(tbl.floor).trim() !== "") {
        set.add(String(tbl.floor));
      }
    });
    rawLayouts.forEach((lay) => {
      if (lay.floor !== undefined && lay.floor !== null && String(lay.floor).trim() !== "") {
        set.add(String(lay.floor));
      }
    });
    if (set.size === 0) set.add("0");
    return Array.from(set).sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  }, [rawTables, rawLayouts]);

  const [currentFloor, setCurrentFloor] = useState("0");

  useEffect(() => {
    if (zones.length > 0 && !zones.includes(currentFloor)) {
      setCurrentFloor(zones[0]);
    }
  }, [zones, currentFloor]);

  // Edit Mode state
  const [isEditMode, setIsEditMode] = useState(false);
  const [isSaving, setIsSaving] = useState(false);
  const [isDrawingWall, setIsDrawingWall] = useState(false);
  const [editableTables, setEditableTables] = useState([]);

  // View mode: "canvas" (floor plan) | "grid" (dense pill grid)
  const DEFAULT_VIEW_STORAGE_KEY = "restropro_tables_default_view";
  const [defaultViewMode, setDefaultViewMode] = useState(() => {
    try {
      return localStorage.getItem(DEFAULT_VIEW_STORAGE_KEY) === "grid" ? "grid" : "canvas";
    } catch {
      return "canvas";
    }
  });
  const [viewMode, setViewMode] = useState(() => {
    try {
      return localStorage.getItem(DEFAULT_VIEW_STORAGE_KEY) === "grid" ? "grid" : "canvas";
    } catch {
      return "canvas";
    }
  });

  const handleSetDefaultViewMode = useCallback(
    (mode) => {
      const normalized = mode === "grid" ? "grid" : "canvas";
      try {
        localStorage.setItem(DEFAULT_VIEW_STORAGE_KEY, normalized);
      } catch {
        // ignore storage quota/privacy errors
      }
      setDefaultViewMode(normalized);
      toast.success(
        normalized === "grid"
          ? t("tables.default_set_grid", "Default view set to Grid View")
          : t("tables.default_set_floor_plan", "Default view set to Floor Plan")
      );
    },
    [t]
  );
  const [floorSettings, setFloorSettings] = useState({
    show_cashier: true,
    cashier_x: 60,
    cashier_y: 260,
    cashier_w: 80,
    cashier_h: 180,
    cashier_rotation: 0,
    floor_plan_image: null,
    floor_plan_opacity: 0.8,
    floor_plan_fit: "contain",
    walls: [],
  });

  // Drawer and Selection State (starts closed by default for full-screen floor plan)
  const [isDrawerOpen, setIsDrawerOpen] = useState(false);
  const [selectedTableId, setSelectedTableId] = useState(null);
  const [activeFilter, setActiveFilter] = useState(null); // Bindo status filter key

  // Merged tables state (pairs of table IDs: [[id1, id2], [id2, id3]])
  const [mergedPairs, setMergedPairs] = useState(() => {
    try {
      const saved = localStorage.getItem(`bindo_merged_pairs_${currentFloor}`);
      return saved ? JSON.parse(saved) : [];
    } catch {
      return [];
    }
  });

  const [isMergeMode, setIsMergeMode] = useState(false);
  const [mergeSourceId, setMergeSourceId] = useState(null);
  const [mergeModalData, setMergeModalData] = useState(null); // { isOpen: bool, mode: "merge_orders"|"link_empty"|"unlink", sourceTable, targetTable }
  const [isMergingSubmitting, setIsMergingSubmitting] = useState(false);

  // Modals state
  const [activeDetailsTable, setActiveDetailsTable] = useState(null);
  const [isAddEditModalOpen, setIsAddEditModalOpen] = useState(false);
  const [isAllTablesModalOpen, setIsAllTablesModalOpen] = useState(false);
  const [editingTableData, setEditingTableData] = useState(null);

  // In-place Payment Modal & Live Order Items Summary
  const [isPayModalOpen, setIsPayModalOpen] = useState(false);
  const [payTable, setPayTable] = useState(null);
  const [activeOrderSummary, setActiveOrderSummary] = useState(null);
  const [isLoadingOrderSummary, setIsLoadingOrderSummary] = useState(false);
  const [isCustomerModalOpen, setIsCustomerModalOpen] = useState(false);

  // Table Management Modals (Move Table, Move Items, Split Checks)
  const [isMoveTableModalOpen, setIsMoveTableModalOpen] = useState(false);
  const [moveTableSource, setMoveTableSource] = useState(null);
  const [isMoveItemModalOpen, setIsMoveItemModalOpen] = useState(false);
  const [moveItemSource, setMoveItemSource] = useState(null);
  const [isSplitDrawerOpen, setIsSplitDrawerOpen] = useState(false);
  const [splitDrawerOrder, setSplitDrawerOrder] = useState(null);

  // Sync state when floor or layouts change
  useEffect(() => {
    const currentLayout = rawLayouts.find((l) => normalizeFloor(l.floor) === normalizeFloor(currentFloor));
    if (currentLayout && Array.isArray(currentLayout.merged_pairs)) {
      setMergedPairs(currentLayout.merged_pairs);
    } else {
      try {
        const saved = localStorage.getItem(`bindo_merged_pairs_${currentFloor}`);
        setMergedPairs(saved ? JSON.parse(saved) : []);
      } catch {
        setMergedPairs([]);
      }
    }
  }, [rawLayouts, currentFloor]);

  const normalizeFloor = (f) => {
    if (f === null || f === undefined) return "";
    return String(f)
      .trim()
      .replace(/[០-៩]/g, (d) => "0123456789"["០១២៣៤៥៦៧៨៩".indexOf(d)]);
  };

  useEffect(() => {
    if (!isEditMode) {
      setEditableTables(rawTables);
      const currentLayout = rawLayouts.find((l) => normalizeFloor(l.floor) === normalizeFloor(currentFloor));
      setFloorSettings({
        show_cashier: currentLayout?.show_cashier !== 0,
        cashier_x: currentLayout?.cashier_x ?? 60,
        cashier_y: currentLayout?.cashier_y ?? 260,
        cashier_w: currentLayout?.cashier_w ?? 80,
        cashier_h: currentLayout?.cashier_h ?? 180,
        cashier_rotation: currentLayout?.cashier_rotation ?? 0,
        floor_plan_image: currentLayout?.floor_plan_image ?? null,
        floor_plan_opacity: currentLayout?.floor_plan_opacity ?? 0.8,
        floor_plan_fit: currentLayout?.floor_plan_fit ?? "contain",
        walls: Array.isArray(currentLayout?.walls) ? currentLayout.walls : [],
      });
    }
  }, [rawTables, rawLayouts, currentFloor, isEditMode]);

  // Real-time socket listener
  useEffect(() => {
    if (!socket) return;
    const handleTableStatusUpdate = () => mutate();
    const handleNewOrder = () => mutate();
    const handleOrderUpdate = () => mutate();

    socket.on("table_status_update", handleTableStatusUpdate);
    socket.on("new_order", handleNewOrder);
    socket.on("order_update", handleOrderUpdate);

    return () => {
      socket.off("table_status_update", handleTableStatusUpdate);
      socket.off("new_order", handleNewOrder);
      socket.off("order_update", handleOrderUpdate);
    };
  }, [socket, mutate]);

  // Tables on current floor
  const tablesOnFloor = useMemo(() => {
    const list = isEditMode ? editableTables : rawTables;
    return list.filter((tbl) => normalizeFloor(tbl.floor) === normalizeFloor(currentFloor));
  }, [isEditMode, editableTables, rawTables, currentFloor]);

  // Selected table object
  const selectedTable = useMemo(() => {
    if (!selectedTableId) return null;
    return tablesOnFloor.find((t) => String(t.id) === String(selectedTableId)) || null;
  }, [tablesOnFloor, selectedTableId]);

  // Live order counters for Top Bar
  const { dineInCount, pickUpCount } = useMemo(() => {
    let dineIn = 0;
    let pickUp = 0;
    rawTables.forEach((t) => {
      if (t.active_order_id) {
        if (t.delivery_type === "takeaway") pickUp++;
        else dineIn++;
      }
    });
    return { dineInCount: dineIn, pickUpCount: pickUp };
  }, [rawTables]);

  // Live Metrics for Bottom Status Bar
  const bindoMetrics = useMemo(() => {
    const counts = {
      all: tablesOnFloor.length,
      available: 0,
      occupied: 0,
      seated: 0,
      ordered: 0,
      ck_dropped: 0,
      paid: 0,
      unsent: 0,
      alert: 0,
      over_time: 0,
      reserved: 0,
      multiple: 0,
      blocked: 0,
      total_pax: 0,
    };

    tablesOnFloor.forEach((tbl) => {
      const statusKey = getTableBindoStatus(tbl);
      if (counts[statusKey] !== undefined) {
        counts[statusKey]++;
      }
      if (tbl.active_order_id) {
        counts.occupied++;
        counts.total_pax += Number(tbl.seating_capacity || 2);
      }
    });

    return counts;
  }, [tablesOnFloor]);

  // Seated tables list for Drawer
  const seatedTablesList = useMemo(() => {
    return tablesOnFloor.filter((t) => Boolean(t.active_order_id));
  }, [tablesOnFloor]);

  // Execute backend table merge
  const executeMergeTables = async (secondaryTable, masterTable) => {
    try {
      setIsMergingSubmitting(true);
      await mergeTables(secondaryTable.id, masterTable.id, currentFloor);
      toast.success(t("tables.merge_updated", "Tables merged successfully!"));
      setMergeModalData(null);
      await mutate();
    } catch (err) {
      console.error(err);
      toast.error(err?.response?.data?.message || t("common.error", "Failed to merge tables"));
    } finally {
      setIsMergingSubmitting(false);
    }
  };

  // Execute backend table unlink
  const executeUnlinkTables = async (tableA, tableB) => {
    try {
      setIsMergingSubmitting(true);
      await unlinkTables(tableA.id, tableB.id, currentFloor);
      toast.success(t("tables.unlink_updated", "Tables unlinked successfully!"));
      setMergeModalData(null);
      await mutate();
    } catch (err) {
      console.error(err);
      toast.error(err?.response?.data?.message || t("common.error", "Failed to unlink tables"));
    } finally {
      setIsMergingSubmitting(false);
    }
  };

  // Handle splitting items back when unlinking
  const handleSplitItemsBack = async (masterTable, secondaryTable) => {
    try {
      setMergeModalData(null);
      setMoveItemSource(masterTable);
      if (masterTable?.active_order_id) {
        setIsLoadingOrderSummary(true);
        const res = await getCompleteOrderPaymentSummary(getTableOrderIds(masterTable));
        if (res?.data) setActiveOrderSummary(res.data);
      }
      setIsMoveItemModalOpen(true);
    } catch (err) {
      console.error(err);
      toast.error(t("common.error", "Failed to open move item modal"));
    } finally {
      setIsLoadingOrderSummary(false);
    }
  };

  // Table click handler
  const handleTableClick = useCallback(
    (table) => {
      if (isMergeMode) {
        if (!mergeSourceId) {
          setMergeSourceId(table.id);
          toast(t("tables.merge_select_second", "Select a second table to link/merge"), { icon: "" });
        } else if (String(mergeSourceId) === String(table.id)) {
          setMergeSourceId(null);
        } else {
          const source = tablesOnFloor.find((t) => String(t.id) === String(mergeSourceId));
          const target = table;
          if (!source || !target) {
            setMergeSourceId(null);
            return;
          }

          const isAlreadyLinked = mergedPairs.some(
            ([a, b]) =>
              (String(a) === String(source.id) && String(b) === String(target.id)) ||
              (String(a) === String(target.id) && String(b) === String(source.id))
          );

          if (isAlreadyLinked) {
            // Unlink confirmation
            setMergeModalData({
              isOpen: true,
              mode: "unlink",
              sourceTable: source,
              targetTable: target,
            });
            setMergeSourceId(null);
            return;
          }

          const hasSourceOrder = Boolean(source.active_order_id);
          const hasTargetOrder = Boolean(target.active_order_id);

          if (hasSourceOrder && hasTargetOrder) {
            setMergeModalData({
              isOpen: true,
              mode: "merge_orders",
              sourceTable: source,
              targetTable: target,
            });
          } else if (hasSourceOrder || hasTargetOrder) {
            setMergeModalData({
              isOpen: true,
              mode: "link_empty",
              sourceTable: hasSourceOrder ? source : target,
              targetTable: hasSourceOrder ? target : source,
            });
          } else {
            // Both empty: merge and link directly
            executeMergeTables(source, target);
          }

          setMergeSourceId(null);
        }
        return;
      }

      // If in edit mode, select table for editing without opening drawer
      if (isEditMode) {
        setSelectedTableId(table.id);
        return;
      }

      // Normal click: select table and show actions in drawer
      setSelectedTableId(table.id);
      setIsDrawerOpen(true);
    },
    [isMergeMode, mergeSourceId, tablesOnFloor, mergedPairs, currentFloor, isEditMode, t]
  );

  // Edit Mode Actions
  const handleEnterEditMode = () => {
    setEditableTables([...rawTables]);
    setIsEditMode(true);
    setIsDrawingWall(false);
    setSelectedTableId(null);
    setIsMergeMode(false);
  };

  const handleCancelEditMode = () => {
    setEditableTables([...rawTables]);
    setIsEditMode(false);
    setIsDrawingWall(false);
    setSelectedTableId(null);
  };

  const handleSaveLayout = async () => {
    try {
      setIsSaving(true);
      toast.loading(t("common.saving", "Saving layout..."));
      const tablesToSave = editableTables
        .filter((tbl) => String(tbl.floor) === String(currentFloor))
        .map((tbl) => ({
          id: tbl.id,
          pos_x: tbl.pos_x,
          pos_y: tbl.pos_y,
          shape: tbl.shape,
          rotation: tbl.rotation,
        }));

      await saveStoreTablesLayout(currentFloor, tablesToSave, floorSettings);
      await mutate();
      toast.dismiss();
      toast.success(t("tables.layout_saved", "Floor layout saved successfully!"));
      setIsEditMode(false);
    } catch (err) {
      toast.dismiss();
      toast.error(err?.response?.data?.message || t("common.error", "Failed to save layout"));
      console.error(err);
    } finally {
      setIsSaving(false);
    }
  };

  const handleTableUpdate = (id, updates) => {
    setEditableTables((prev) =>
      prev.map((tbl) => (tbl.id === id ? { ...tbl, ...updates } : tbl))
    );
  };

  const handleTableDelete = async (table) => {
    const isConfirm = await confirm({
      title: t("table_settings.delete_table", "Delete Table"),
      description: t("table_settings.are_you_sure", "Are you sure you want to delete this table?"),
      itemName: table.table_title,
    });
    if (!isConfirm) return;

    try {
      toast.loading(t("table_settings.please_wait", "Please wait..."));
      await deleteTable(table.id);
      await mutate();
      setEditableTables((prev) => prev.filter((t) => t.id !== table.id));
      setSelectedTableId(null);
      toast.dismiss();
      toast.success(t("table_settings.store_table_details_deleted", "Table deleted successfully"));
    } catch (err) {
      toast.dismiss();
      toast.error(err?.response?.data?.message || t("table_settings.something_went_wrong"));
    }
  };

  const handleFloorPlanUpload = async (file) => {
    try {
      toast.loading(t("common.uploading", "Uploading floor plan..."));
      const res = await uploadFloorPlanImage(currentFloor, file);
      toast.dismiss();
      if (res?.data?.success) {
        toast.success(t("tables.floor_plan_uploaded", "Floor plan uploaded successfully!"));
        setFloorSettings((prev) => ({
          ...prev,
          floor_plan_image: res.data.imageURL,
        }));
        await mutate();
      }
    } catch (err) {
      toast.dismiss();
      toast.error(err?.response?.data?.message || t("common.error", "Failed to upload floor plan"));
      console.error(err);
    }
  };

  const handleFloorPlanDelete = async () => {
    const isConfirm = await confirm({
      title: t("tables.remove_floor_plan", "Remove Floor Plan"),
      description: t("tables.confirm_delete_floor_plan", "Are you sure you want to remove the floor plan image for this floor?"),
      confirmText: t("common.remove", "Remove"),
    });
    if (!isConfirm) return;

    try {
      toast.loading(t("common.deleting", "Removing floor plan..."));
      const res = await deleteFloorPlanImage(currentFloor);
      toast.dismiss();
      if (res?.data?.success) {
        toast.success(t("tables.floor_plan_deleted", "Floor plan removed successfully!"));
        setFloorSettings((prev) => ({
          ...prev,
          floor_plan_image: null,
        }));
        await mutate();
      }
    } catch (err) {
      toast.dismiss();
      toast.error(err?.response?.data?.message || t("common.error", "Failed to remove floor plan"));
      console.error(err);
    }
  };

  // Fetch active order breakdown when an occupied table is selected
  useEffect(() => {
    if (!selectedTable || !selectedTable.active_order_id) {
      setActiveOrderSummary(null);
      return;
    }

    let isMounted = true;
    setIsLoadingOrderSummary(true);
    getCompleteOrderPaymentSummary(getTableOrderIds(selectedTable))
      .then((res) => {
        if (isMounted && res?.status === 200 && res?.data) {
          setActiveOrderSummary(res.data);
        }
      })
      .catch((err) => {
        console.warn("Could not load active order summary:", err);
      })
      .finally(() => {
        if (isMounted) setIsLoadingOrderSummary(false);
      });

    return () => {
      isMounted = false;
    };
  }, [selectedTable?.id, selectedTable?.active_order_id, getTableOrderIds(selectedTable).join(",")]);

  // Primary Table Action 1: Add Menu Items -> Direct POS Launch
  const handleAddMenuItems = (table) => {
    if (!table) return;
    navigate("/dashboard/pos", {
      state: {
        selectedTableId: table.id,
        selectedTableTitle: `${table.table_title} (${table.seating_capacity || 2} ${t("pos.person", "persons")}) - ${table.floor}`,
        deliveryType: "dinein",
        activeOrderId: table.active_order_id || null,
        activeTokenNo: table.active_order_token || null,
      },
    });
  };

  // Primary Table Action 2: In-place Settle Bill & Free Table
  const handlePayTable = (table) => {
    if (!table || !table.active_order_id) {
      toast.error(t("tables.no_active_order_to_pay", "This table does not have an active order to pay."));
      return;
    }
    if ((table.active_split_status || table.split_status) === "split_in_progress") {
      handleSplitChecks(table);
      return;
    }
    setPayTable(table);
    setIsPayModalOpen(true);
  };

  // Customer Management Handlers
  const handleOpenCustomerModal = () => {
    setIsCustomerModalOpen(true);
  };

  const handleAssignCustomer = async (customer) => {
    if (!selectedTable) return;
    try {
      if (selectedTable.active_order_id) {
        await updateOrderCustomer(selectedTable.active_order_id, customer.phone, "CUSTOM");
        toast.success(t("customers.assigned_to_table", `Assigned ${customer.name} to Table ${selectedTable.table_title}`));
        await mutate();
      } else {
        // Available table: launch POS with this customer pre-selected
        navigate("/dashboard/pos", {
          state: {
            selectedTableId: selectedTable.id,
            selectedTableTitle: `${selectedTable.table_title} (${selectedTable.seating_capacity || 2} ${t("pos.person", "persons")}) - ${selectedTable.floor}`,
            deliveryType: "dinein",
            customer: customer,
            customerType: "CUSTOM",
          },
        });
      }
    } catch (err) {
      console.error(err);
      toast.error(err?.response?.data?.message || t("common.error", "Failed to assign customer"));
    }
  };

  const handleResetToWalkin = async () => {
    if (!selectedTable || !selectedTable.active_order_id) return;
    try {
      await updateOrderCustomer(selectedTable.active_order_id, null, "WALKIN");
      toast.success(t("customers.reset_to_walkin_success", "Table reset to Walk-in Guest"));
      await mutate();
    } catch (err) {
      console.error(err);
      toast.error(err?.response?.data?.message || t("common.error", "Failed to reset customer"));
    }
  };

  // Item Void / Cancellation Handler
  // Void / comp / discount a line already sent to the kitchen (reason + manager approval).
  const [adjustTarget, setAdjustTarget] = useState(null);
  const currencySymbol = CURRENCIES.find((c) => c.cc === storeSettings?.currency)?.symbol || currency;

  const handleVoidOrderItem = (item) => {
    setAdjustTarget(item);
  };

  const refreshActiveSummary = async () => {
    await mutate();
    if (selectedTable?.active_order_id) {
      const updatedSummary = await getCompleteOrderPaymentSummary(getTableOrderIds(selectedTable));
      if (updatedSummary?.data) {
        setActiveOrderSummary(updatedSummary.data);
      }
    }
  };

  // Hold & fire: send a held course to the kitchen and print its ticket.
  const handleFireCourse = async (orderId, course) => {
    try {
      const res = await fireOrderItems(orderId, course);
      const fired = res?.data?.fired || [];
      if (fired.length === 0) {
        toast(t("pos_ops.nothing_on_hold", "Nothing on hold"));
      } else {
        toast.success(t("pos_ops.course_fired", "Course {{course}} sent to the kitchen", { course: course || "" }));
        const order = res.data.order || {};
        triggerPrintToken({
          tokenNo: order.token_no,
          orderId: order.id,
          tableId: order.table_id,
          tableName: order.table_title,
          deliveryType: order.delivery_type,
          ticketBanner: course ? `FIRE COURSE ${course}` : "FIRE",
          cartItems: fired,
          printSettings: printSettingsData,
          storeSettings,
        }).catch(() => {});
      }
      await refreshActiveSummary();
    } catch (err) {
      console.error(err);
      toast.error(err?.response?.data?.message || t("common.error", "Something went wrong"));
    }
  };

  const handleOrderItemAdjusted = async (result) => {
    const itemName = adjustTarget?.item_title || adjustTarget?.title || "Item";
    if (result?.action === "void") {
      toast.success(t("orders.item_voided_successfully", { name: itemName, defaultValue: "Voided {{name}}" }));
      // Tell the station to stop making it.
      if (result.ticket && result.itemStatus !== "completed" && result.itemStatus !== "delivered") {
        const ticket = result.ticket;
        triggerPrintToken({
          ...ticket,
          ticketBanner: "VOID",
          cartItems: [{ ...ticket.item, addons: adjustTarget?.addons || [] }],
          printSettings: printSettingsData,
          storeSettings,
        }).catch(() => {});
      }
    } else if (result?.action === "restore") {
      toast.success(t("pos_ops.back_to_full_price", "Back to full price"));
    } else {
      toast.success(result?.action === "comp" ? t("pos_ops.line_comped", "Item comped") : t("pos_ops.line_discounted", "Discount applied"));
    }
    try {
      await refreshActiveSummary();
    } catch (err) {
      console.error(err);
    }
  };

  // Quick Order Action -> Direct POS Launch
  const handleNewOrder = (orderType, table) => {
    if (orderType === "dine_in" && table) {
      handleAddMenuItems(table);
    } else if (orderType === "take_away") {
      navigate("/dashboard/pos", { state: { deliveryType: "takeaway" } });
    } else if (orderType === "delivery") {
      navigate("/dashboard/pos", { state: { deliveryType: "delivery" } });
    } else {
      navigate("/dashboard/pos");
    }
  };

  const handleMoveTable = (table) => {
    if (!table || !table.active_order_id) {
      toast.error(t("tables.select_active_table_to_move", "Please select an active table with an open order to move"));
      return;
    }
    setMoveTableSource(table);
    setIsMoveTableModalOpen(true);
  };

  const handleMoveLineItem = (table) => {
    if (!table || !table.active_order_id) {
      toast.error(t("tables.select_active_table_to_move_item", "Please select an active table with ordered items"));
      return;
    }
    setMoveItemSource(table);
    setIsMoveItemModalOpen(true);
  };

  const handleSplitChecks = async (table) => {
    if (!table || !table.active_order_id) {
      toast.error(t("tables.select_active_table_to_split", "Please select an active table to split checks"));
      return;
    }

    try {
      let summary = activeOrderSummary;
      // Totals must cover only the order being split, not every order on the table
      const isCurrentSummary =
        summary?.orders?.length === 1 &&
        Number(summary.orders[0].id) === Number(table.active_order_id);

      if (!isCurrentSummary || !summary?.orders) {
        const res = await getCompleteOrderPaymentSummary([table.active_order_id]);
        if (res?.status === 200 && res?.data) {
          summary = res.data;
        }
      }

      // Extract items from summary.orders (as returned by complete-order-payment-summary)
      let rawItems = [];
      if (Array.isArray(summary?.orders)) {
        // Split checks are per order on the backend, so only split the latest one
        rawItems = summary.orders
          .filter((o) => Number(o.id) === Number(table.active_order_id))
          .flatMap((o) => o.items || [])
          .filter((it) => it.status !== "cancelled");
      } else if (Array.isArray(summary?.kitchenOrdersItems)) {
        rawItems = summary.kitchenOrdersItems.filter((it) => it.status !== "cancelled");
      }

      const items = rawItems.map((it) => {
        let addonsTotal = 0;
        if (Array.isArray(it.addons)) {
          addonsTotal = it.addons.reduce((sum, a) => sum + Number(a.price || 0), 0);
        }
        const unitPrice = Number(it.variant_price || it.price || 0) + addonsTotal;
        return {
          id: it.id,
          order_item_id: it.id,
          item_id: it.item_id,
          item_title: it.item_title || it.title || "Item",
          title: it.item_title || it.title || "Item",
          price: unitPrice,
          quantity: Number(it.quantity || 1),
          variant_title: it.variant_title || null,
        };
      });

      const calculatedSubtotal = Number(
        summary?.subtotal || items.reduce((sum, it) => sum + it.price * it.quantity, 0)
      );
      const calculatedTax = Number(summary?.taxTotal || 0);
      const calculatedService = Number(summary?.serviceChargeTotal || 0);
      const calculatedTotal = Number(
        summary?.total || (calculatedSubtotal + calculatedTax + calculatedService)
      );

      setSplitDrawerOrder({
        id: table.active_order_id,
        order_ids: [table.active_order_id],
        table_title: table.table_title,
        token_no: table.active_order_token || table.active_order_id,
        subtotal: calculatedSubtotal,
        total: calculatedTotal,
        tax_total: calculatedTax,
        service_charge_total: calculatedService,
        items: items,
      });
      setIsSplitDrawerOpen(true);
    } catch (err) {
      console.error("Failed to load table items for splitting:", err);
      toast.error(t("tables.failed_to_load_items", "Failed to load order items for splitting"));
    }
  };

  const handlePrintBill = async (table) => {
    if (!table || !table.active_order_id) {
      toast.error(t("tables.select_active_table_to_print", "Please select an active table with an open order"));
      return;
    }

    try {
      const orderIdsArr = getTableOrderIds(table);
      let summary = activeOrderSummary;
      const summaryOrderIds = (summary?.orders || []).map((o) => Number(o.id)).sort().join(",");
      const targetOrderIds = [...orderIdsArr].map(Number).sort().join(",");

      if (!summary?.orders?.length || summaryOrderIds !== targetOrderIds) {
        toast.loading(t("orders.loading_message", "Loading bill..."));
        const res = await getCompleteOrderPaymentSummary(orderIdsArr);
        toast.dismiss();
        if (res?.status === 200 && res?.data) {
          summary = res.data;
        }
      }

      if (!summary?.orders?.length) {
        toast.error(t("tables.failed_to_load_items", "Failed to load order items"));
        return;
      }

      const {
        subtotal,
        taxTotal,
        serviceChargeTotal,
        discountType,
        discountValue,
        discountTotal,
        total,
        orders: ordersArr,
      } = summary;

      const formattedItems = [];
      for (const o of ordersArr || []) {
        (o.items || []).forEach((i) => {
          const variant = i.variant_id
            ? { id: i.variant_id, title: i.variant_title, price: i.variant_price }
            : null;
          formattedItems.push({
            ...i,
            title: i.item_title || i.title,
            addons_ids: i?.addons?.length > 0 ? i.addons.map((a) => a.id) : [],
            variant,
          });
        });
      }

      const firstOrder = ordersArr?.[0] || {};
      const tokenNo = ordersArr
        .map((o) => o.token_no)
        .filter(Boolean)
        .join(", ");

      await triggerPrintReceipt({
        cartItems: formattedItems,
        deliveryType: firstOrder.delivery_type || table.delivery_type || "dinein",
        customerType: firstOrder.customer_type || (table.customer_name ? "CUSTOM" : "WALKIN"),
        customer: {
          id: firstOrder.customer_id || null,
          name: firstOrder.customer_name || table.customer_name || "Walk-in Guest",
          phone: firstOrder.customer_phone || table.customer_phone || "",
        },
        tableId: table.id,
        table: {
          table_id: table.id,
          table_title: table.table_title,
          floor: table.floor,
        },
        currency,
        storeSettings,
        printSettings: printSettingsData,
        itemsTotal: subtotal,
        discountType,
        discountValue,
        discountAmount: discountTotal || 0,
        customer_group_id: firstOrder.customer_group_id || null,
        customer_group_name: firstOrder.customer_group_name || null,
        customer_group_discount: Number(firstOrder.customer_group_discount_total || 0),
        taxTotal,
        serviceChargeTotal,
        payableTotal: total,
        tokenNo: tokenNo || table.active_order_token || table.active_order_id,
        orderIds: orderIdsArr.join(", "),
        paymentStatus: "unpaid",
      });
    } catch (err) {
      toast.dismiss();
      console.error("Failed to print customer bill:", err);
      toast.error(t("common.error", "Failed to print bill"));
    }
  };

  const handlePrintSubReceipt = (sub, order, mode = "receipt") => {
    const formattedItems = (sub.items || []).map((it) => ({
      title: it.item_title,
      variant: it.variant_title ? { title: it.variant_title } : null,
      price: it.price,
      quantity: it.quantity,
    }));

    triggerPrintReceipt({
      order_id: `${order?.token_no || order?.id} (${sub.seat_label})`,
      order_title: `${order?.table_title ? order.table_title + " - " : ""}${sub.seat_label}`,
      token_no: sub.sub_invoice_number,
      customer_type: "dinein",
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
      printSettings: printSettingsData,
      storeSettings: storeSettings,
    });
  };

  const handleSeatReservation = (res) => {
    if (selectedTable) {
      toast.success(
        t("tables.reservation_seated_at_table", `Seated ${res.customer_name || "Guest"} at Table ${selectedTable.table_title}`)
      );
      handleNewOrder("dine_in", selectedTable);
    } else {
      toast(t("tables.select_table_first_to_seat", "Select a table on the floor plan first, then click Seat"), {
        icon: "",
      });
    }
  };

  return (
    <Page className="flex-1 w-full h-screen max-h-screen min-h-0 flex flex-col p-0 overflow-hidden bg-white dark:bg-zinc-950">
      {/* 1. Top Zone & Order Counters Bar */}
      <BindoTopBar
        zones={zones}
        currentZone={currentFloor}
        onSelectZone={async (zone) => {
          if (isEditMode) {
            const confirmChange = await confirm({
              title: t("tables.unsaved_changes", "Unsaved Changes"),
              description: t("tables.switch_floor_warning", "You have unsaved changes. Switch floor anyway?"),
              confirmText: t("tables.switch_floor", "Switch Floor"),
            });
            if (!confirmChange) return;
          }
          setCurrentFloor(zone);
          setSelectedTableId(null);
        }}
        onAddZone={() => {
          const nextZone = prompt(t("tables.enter_zone_name", "Enter new Zone / Floor:"));
          if (nextZone && nextZone.trim()) {
            setCurrentFloor(nextZone.trim());
          }
        }}
        isEditMode={isEditMode}
        onEnterEditMode={handleEnterEditMode}
        onSaveEditMode={handleSaveLayout}
        onCancelEditMode={handleCancelEditMode}
        isDrawingWall={isDrawingWall}
        onToggleDrawingWall={() => setIsDrawingWall((prev) => !prev)}
        hasWalls={Array.isArray(floorSettings.walls) && floorSettings.walls.length > 0}
        onClearWalls={async () => {
          const confirmClear = await confirm({
            title: t("tables.clear_walls", "Clear Walls"),
            description: t("tables.confirm_clear_walls", "Are you sure you want to clear all walls on this floor?"),
            confirmText: t("tables.clear_walls", "Clear Walls"),
          });
          if (confirmClear) {
            setFloorSettings((prev) => ({ ...prev, walls: [] }));
          }
        }}
        showCashier={Boolean(floorSettings.show_cashier)}
        onToggleCashier={() =>
          setFloorSettings((prev) => ({ ...prev, show_cashier: !prev.show_cashier }))
        }
        dineInCount={dineInCount}
        pickUpCount={pickUpCount}
        isSocketConnected={isSocketConnected}
        isSaving={isSaving}
        isDrawerOpen={isDrawerOpen}
        onToggleDrawer={() => setIsDrawerOpen((prev) => !prev)}
        viewMode={viewMode}
        onToggleViewMode={() => {
          setViewMode((prev) => (prev === "canvas" ? "grid" : "canvas"));
          // Close drawer when switching modes
          setIsDrawerOpen(false);
          setSelectedTableId(null);
        }}
        defaultViewMode={defaultViewMode}
        onSetDefaultViewMode={handleSetDefaultViewMode}
      />

      {/* 2. Main Content: Floor Plan Canvas OR Dense Grid View */}
      <div className="relative flex-1 w-full min-h-0 overflow-hidden flex">
        {viewMode === "grid" ? (
          /* ── Dense Grid View ─────────────────────────────── */
          <TableGridView
            tables={rawTables}
            zones={zones}
            currentFloor={currentFloor}
            currency={currency}
            selectedTableId={selectedTableId}
            activeFilter={activeFilter}
            onSelectFilter={setActiveFilter}
            onSelectZone={(zone) => {
              setCurrentFloor(zone);
              setSelectedTableId(null);
            }}
            onTableClick={handleTableClick}
            onNewOrder={(table) => handleAddMenuItems(table)}
            onPayTable={handlePayTable}
            onMoveTable={handleMoveTable}
            onSplitChecks={handleSplitChecks}
            onRefresh={() => mutate()}
            isRefreshing={isLoading}
            isSocketConnected={isSocketConnected}
            dineInCount={dineInCount}
            pickUpCount={pickUpCount}
          />
        ) : (
          /* ── Floor Plan Canvas ──────────────────────────── */
          <>
            <div className="flex-1 h-full relative overflow-hidden">
              {isMergeMode && (
                <div className="absolute top-3 left-1/2 -translate-x-1/2 z-40 bg-amber-500 text-white px-4 py-2 rounded-2xl shadow-xl flex items-center gap-3 animate-fade-in border border-amber-400">
                  <span className="text-xs font-black">
                     {t("tables.merge_mode_banner", "Merge Mode: Tap any 2 tables to link / unlink them on the floor plan")}
                  </span>
                  <button
                    type="button"
                    onClick={() => {
                      setIsMergeMode(false);
                      setMergeSourceId(null);
                    }}
                    className="px-2.5 py-1 bg-white text-amber-900 text-xs font-black rounded-xl hover:bg-amber-100 transition cursor-pointer"
                  >
                    {t("common.done", "Done")}
                  </button>
                </div>
              )}
              <FloorPlanCanvas
                tables={tablesOnFloor}
                currency={currency}
                floorSettings={floorSettings}
                mergedPairs={mergedPairs}
                isMergeMode={isMergeMode}
                mergeSourceId={mergeSourceId}
                isEditMode={isEditMode}
                isDrawingWall={isDrawingWall}
                selectedTableId={selectedTableId}
                activeFilter={activeFilter}
                onSelectTable={(id) => {
                  setSelectedTableId(id);
                  if (!id) setIsDrawerOpen(false);
                }}
                onTableClick={handleTableClick}
                onTableUpdate={handleTableUpdate}
                onTableDelete={handleTableDelete}
                onOpenEditModal={(table) => {
                  setEditingTableData(table);
                  setIsAddEditModalOpen(true);
                }}
                onFloorSettingsChange={setFloorSettings}
                onFloorPlanUpload={handleFloorPlanUpload}
                onFloorPlanDelete={handleFloorPlanDelete}
                canvasHeight="100%"
              />
            </div>

            {/* Right Sliding Drawer */}
            {isDrawerOpen && (
              <BindoActionDrawer
                isOpen={isDrawerOpen}
                onClose={() => {
                  setIsDrawerOpen(false);
                  setSelectedTableId(null);
                }}
                selectedTable={selectedTable}
                isMergeMode={isMergeMode}
                onToggleMergeMode={() => {
                  setIsMergeMode((prev) => !prev);
                  setMergeSourceId(null);
                }}
                onMoveTable={handleMoveTable}
                onSplitChecks={handleSplitChecks}
                onMoveLineItem={handleMoveLineItem}
                onNewOrder={handleNewOrder}
                onAddMenuItems={handleAddMenuItems}
                onPayTable={handlePayTable}
                onPrintBill={handlePrintBill}
                onOpenCustomerModal={handleOpenCustomerModal}
                onVoidItem={handleVoidOrderItem}
                onFireCourse={handleFireCourse}
                activeOrderSummary={activeOrderSummary}
                isLoadingOrderSummary={isLoadingOrderSummary}
                onEditTable={(table) => {
                  setEditingTableData(table);
                  setIsAddEditModalOpen(true);
                }}
                currency={currency}
                storeSettings={storeSettings}
                onRefreshTables={() => mutate()}
              />
            )}
          </>
        )}

        {/* Floating drawer for Grid mode */}
        {viewMode === "grid" && isDrawerOpen && (
          <BindoActionDrawer
            isOpen={isDrawerOpen}
            onClose={() => {
              setIsDrawerOpen(false);
              setSelectedTableId(null);
            }}
            selectedTable={selectedTable}
            isMergeMode={isMergeMode}
            onToggleMergeMode={() => {
              setIsMergeMode((prev) => !prev);
              setMergeSourceId(null);
            }}
            onMoveTable={handleMoveTable}
            onSplitChecks={handleSplitChecks}
            onMoveLineItem={handleMoveLineItem}
            onNewOrder={handleNewOrder}
            onAddMenuItems={handleAddMenuItems}
            onPayTable={handlePayTable}
            onPrintBill={handlePrintBill}
            onOpenCustomerModal={handleOpenCustomerModal}
            onVoidItem={handleVoidOrderItem}
                onFireCourse={handleFireCourse}
            activeOrderSummary={activeOrderSummary}
            isLoadingOrderSummary={isLoadingOrderSummary}
            onEditTable={(table) => {
              setEditingTableData(table);
              setIsAddEditModalOpen(true);
            }}
            currency={currency}
            storeSettings={storeSettings}
            onRefreshTables={() => mutate()}
          />
        )}
      </div>

      {/* 3. Bottom Status Bar & Live KPI Counters */}
      <BindoBottomBar
        metrics={bindoMetrics}
        activeFilter={activeFilter}
        onSelectFilter={(key) => setActiveFilter(key)}
        onRefresh={() => mutate()}
        isRefreshing={isLoading}
        isDrawerOpen={isDrawerOpen}
        onToggleDrawer={() => setIsDrawerOpen((prev) => !prev)}
        onAddTable={() => {
          setEditingTableData(null);
          setIsAddEditModalOpen(true);
        }}
        onOpenAllTables={() => setIsAllTablesModalOpen(true)}
        onOpenOptionsMenu={() => {
          if (selectedTable) {
            setEditingTableData(selectedTable);
            setIsAddEditModalOpen(true);
          } else {
            setEditingTableData(null);
            setIsAddEditModalOpen(true);
          }
        }}
      />

      {/* Add / Edit Table Modal */}
      <AddEditTableModal
        isOpen={isAddEditModalOpen}
        onClose={() => {
          setIsAddEditModalOpen(false);
          setEditingTableData(null);
        }}
        initialData={editingTableData}
        tableData={editingTableData}
        currentFloor={currentFloor}
        onSave={async (formData) => {
          try {
            if (formData.id) {
              await updateStoreTable(
                formData.id,
                formData.table_title,
                formData.floor,
                formData.seating_capacity,
                formData.shape,
                formData.rotation
              );
              toast.success(t("table_settings.store_table_details_updated"));
            } else {
              await addNewStoreTable(
                formData.table_title,
                formData.floor,
                formData.seating_capacity,
                formData.shape,
                formData.rotation,
                240,
                160
              );
              toast.success(t("table_settings.store_table_added"));
            }
            await mutate();
          } catch (err) {
            toast.error(err?.response?.data?.message || t("common.error"));
          }
        }}
      />

      {/* Active Table Order Details Modal */}
      {activeDetailsTable && (
        <TableDetailsModal
          table={activeDetailsTable}
          currency={currency}
          onClose={() => setActiveDetailsTable(null)}
          onUpdate={() => mutate()}
        />
      )}

      {/* All Tables Overview (Cards View) Modal */}
      <AllTablesCardsModal
        isOpen={isAllTablesModalOpen}
        onClose={() => setIsAllTablesModalOpen(false)}
        tables={rawTables}
        zones={zones}
        currentFloor={currentFloor}
        onSelectTable={(table) => {
          if (table.floor !== undefined && table.floor !== null && String(table.floor) !== String(currentFloor)) {
            setCurrentFloor(String(table.floor));
          }
          setSelectedTableId(table.id);
          setIsDrawerOpen(true);
          setIsAllTablesModalOpen(false);
        }}
        onNewOrder={(orderType, table) => {
          setIsAllTablesModalOpen(false);
          handleNewOrder(orderType, table);
        }}
        currency={currency}
      />

      {/* 5. In-Place Table Checkout & Settle Bill Modal */}
      {isPayModalOpen && (
        <TablePayModal
          isOpen={isPayModalOpen}
          onClose={() => {
            setIsPayModalOpen(false);
            setPayTable(null);
          }}
          table={payTable}
          currency={currency}
          paymentTypes={paymentTypes}
          printSettings={printSettingsData}
          storeSettings={storeSettings}
          onSuccess={async () => {
            await mutate();
            setSelectedTableId(null);
            setIsDrawerOpen(false);
          }}
        />
      )}

      {/* 6. Customer Search, Create & Assign Modal */}
      {isCustomerModalOpen && (
        <TableCustomerModal
          isOpen={isCustomerModalOpen}
          onClose={() => setIsCustomerModalOpen(false)}
          currentCustomer={
            selectedTable?.customer_name
              ? { name: selectedTable.customer_name, phone: selectedTable.customer_phone }
              : null
          }
          onSelectCustomer={handleAssignCustomer}
          onResetToWalkin={handleResetToWalkin}
        />
      )}

      {/* 7. Move Table (Transfer Order) Modal */}
      {isMoveTableModalOpen && (
        <MoveTableModal
          isOpen={isMoveTableModalOpen}
          onClose={() => {
            setIsMoveTableModalOpen(false);
            setMoveTableSource(null);
          }}
          sourceTable={moveTableSource}
          tables={rawTables}
          onSuccess={async (destTable) => {
            await mutate();
            if (destTable?.id) {
              setSelectedTableId(destTable.id);
            }
          }}
        />
      )}

      {/* 8. Move Items Between Tables Modal */}
      {isMoveItemModalOpen && (
        <MoveItemModal
          isOpen={isMoveItemModalOpen}
          onClose={() => {
            setIsMoveItemModalOpen(false);
            setMoveItemSource(null);
          }}
          sourceTable={moveItemSource}
          activeOrderSummary={activeOrderSummary}
          tables={rawTables}
          currency={currency}
          onSuccess={async () => {
            await mutate();
            if (selectedTable?.active_order_id) {
              const updatedSummary = await getCompleteOrderPaymentSummary(getTableOrderIds(selectedTable));
              if (updatedSummary?.data) setActiveOrderSummary(updatedSummary.data);
            }
          }}
        />
      )}

      {/* 9. Advanced Bill Splitting Drawer */}
      <POSSplitBillDrawer
        isOpen={isSplitDrawerOpen}
        onClose={() => {
          setIsSplitDrawerOpen(false);
          setSplitDrawerOrder(null);
        }}
        order={splitDrawerOrder}
        currency={currency}
        paymentTypes={paymentTypes}
        exchangeRateUsdToKhr={
          storeSettings?.exchange_rate_usd_to_khr ||
          storeSettings?.exchangeRateUsdToKhr ||
          4100
        }
        onPaymentComplete={async (data) => {
          await mutate();
          if (selectedTable?.active_order_id) {
            const updated = await getCompleteOrderPaymentSummary(getTableOrderIds(selectedTable));
            if (updated?.data) setActiveOrderSummary(updated.data);
          }
          if (data?.isFullyCompleted) {
            setIsSplitDrawerOpen(false);
            setSplitDrawerOrder(null);
            setSelectedTableId(null);
          }
        }}
        onPrintSubReceipt={handlePrintSubReceipt}
      />
      {/* 10. Table Merge & Link Confirmation Modal */}
      {mergeModalData?.isOpen && (
        <MergeTableModal
          isOpen={mergeModalData.isOpen}
          mode={mergeModalData.mode}
          sourceTable={mergeModalData.sourceTable}
          targetTable={mergeModalData.targetTable}
          currency={currency}
          isSubmitting={isMergingSubmitting}
          onClose={() => setMergeModalData(null)}
          onConfirmMerge={executeMergeTables}
          onConfirmUnlink={executeUnlinkTables}
          onOpenSplitCheck={handleSplitItemsBack}
        />
      )}

      {/* In-app confirmation dialog (replaces native window.confirm) */}
      <POSLineAdjustDrawer
        isOpen={Boolean(adjustTarget)}
        onClose={() => setAdjustTarget(null)}
        mode="sent"
        currency={currencySymbol}
        line={adjustTarget ? {
          key: `sent-${adjustTarget.id}`,
          orderItemId: adjustTarget.id,
          itemId: adjustTarget.item_id,
          title: adjustTarget.item_title || adjustTarget.title,
          quantity: adjustTarget.quantity,
          unitPrice: Number(adjustTarget.variant_price || adjustTarget.price || 0) +
            (Array.isArray(adjustTarget.addons) ? adjustTarget.addons.reduce((acc, a) => acc + Number(a?.price || 0), 0) : 0),
          originalPrice: adjustTarget.original_price ?? undefined,
          adjustType: adjustTarget.adjust_type,
        } : null}
        onApplied={handleOrderItemAdjusted}
      />
      <ConfirmDialog />
    </Page>
  );
}
