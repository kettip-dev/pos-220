import { collectAllergens } from "../config/dietaryTags";
/**
 * ESC/POS 80mm Thermal Print Engine & RawBT Print Bridge
 * Supports direct network printing via RawBT background service on Android tablets without browser print dialogs.
 */

// ─── ESC/POS Constants ───────────────────────────────────────────────────────────
const ESC = "\x1b";
const GS = "\x1d";

export const ESCPOS = {
  INIT: `${ESC}@`,
  ALIGN_LEFT: `${ESC}a\x00`,
  ALIGN_CENTER: `${ESC}a\x01`,
  ALIGN_RIGHT: `${ESC}a\x02`,
  BOLD_ON: `${ESC}E\x01`,
  BOLD_OFF: `${ESC}E\x00`,
  TEXT_NORMAL: `${GS}!\x00`,
  TEXT_DOUBLE_HEIGHT: `${GS}!\x01`,
  TEXT_DOUBLE_WIDTH: `${GS}!\x10`,
  TEXT_DOUBLE_SIZE: `${GS}!\x11`,
  FEED_LINES: (n = 3) => `${ESC}d${String.fromCharCode(n)}`,
  PAPER_CUT_FULL: `${GS}V\x00`,
  PAPER_CUT_PARTIAL: `${GS}V\x01`,
  DRAWER_KICK: `${ESC}p\x00\x19\xfa`, // Kick RJ11 cash drawer pin 2
};

const DEFAULT_LINE_WIDTH = 48; // Standard 80mm thermal font width

/**
 * Format two columns (left-aligned label, right-aligned value).
 */
export function formatTwoColumns(left, right, width = DEFAULT_LINE_WIDTH) {
  const leftStr = String(left || "");
  const rightStr = String(right || "");
  const spacesNeeded = width - leftStr.length - rightStr.length;

  if (spacesNeeded >= 1) {
    return leftStr + " ".repeat(spacesNeeded) + rightStr;
  }
  // If too long, truncate left text slightly
  const maxLeft = width - rightStr.length - 1;
  const truncatedLeft = leftStr.substring(0, Math.max(0, maxLeft));
  return truncatedLeft + " " + rightStr;
}

/**
 * Create a horizontal dashed divider line.
 */
export function formatDivider(char = "-", width = DEFAULT_LINE_WIDTH) {
  return char.repeat(width);
}

/**
 * Convert string with ESC/POS escape sequences to Uint8Array.
 */
export function stringToBytes(str) {
  const bytes = new Uint8Array(str.length);
  for (let i = 0; i < str.length; i++) {
    bytes[i] = str.charCodeAt(i) & 0xff;
  }
  return bytes;
}

/**
 * Convert Uint8Array to base64 string.
 */
export function bytesToBase64(bytes) {
  let binary = "";
  const len = bytes.byteLength;
  for (let i = 0; i < len; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return window.btoa(binary);
}

/**
 * Build raw ESC/POS byte sequence for Customer Receipt (80mm).
 */
export function buildReceiptEscPos(receiptDetails) {
  const {
    cartItems = [],
    deliveryType,
    customerType,
    customer,
    tableId,
    tableName,
    storeSettings = {},
    printSettings = {},
    itemsTotal = 0,
    discountType,
    discountValue,
    discountAmount = 0,
    appliedPromotions = [],
    promotionDiscountTotal = 0,
    taxTotal = 0,
    serviceChargeTotal = 0,
    payableTotal = 0,
    tokenNo,
    orderId,
    paymentMethod,
    currency = "$",
    dualTenderInfo = null,
    loyaltyPointsRedeemed = 0,
    loyaltyDiscountAmount = 0,
    loyaltyPointsEarned = 0,
  } = receiptDetails;

  const width = (printSettings.page_format == 58 || printSettings.pageFormat == 58) ? 32 : DEFAULT_LINE_WIDTH;
  const autoCut = printSettings.autoCut !== undefined ? printSettings.autoCut : (printSettings.auto_cut !== 0);
  const cashDrawerKick = printSettings.cashDrawerKick !== undefined ? printSettings.cashDrawerKick : (printSettings.cash_drawer_kick !== 0);
  const isCash = (paymentMethod || "").toLowerCase().includes("cash");

  let out = ESCPOS.INIT;

  // 1. Store Header
  if (printSettings.show_store_details != 0 && printSettings.showStoreDetails != 0) {
    if (storeSettings.store_name) {
      out += ESCPOS.ALIGN_CENTER;
      out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_SIZE;
      out += `${storeSettings.store_name}\n`;
      out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;
    }
    if (storeSettings.address) {
      out += ESCPOS.ALIGN_CENTER + `${storeSettings.address}\n`;
    }
    const phoneAndEmail = [
      storeSettings.phone ? `Tel: ${storeSettings.phone}` : null,
      storeSettings.email ? `Email: ${storeSettings.email}` : null,
    ].filter(Boolean).join(" | ");
    if (phoneAndEmail) {
      out += ESCPOS.ALIGN_CENTER + `${phoneAndEmail}\n`;
    }
  }

  // Custom Header
  if (printSettings.header) {
    out += ESCPOS.ALIGN_CENTER + `${printSettings.header}\n`;
  }

  out += ESCPOS.ALIGN_LEFT;
  out += formatDivider("-", width) + "\n";

  // 2. Receipt & Order Metadata
  if (tokenNo) {
    out += formatTwoColumns(`Token: #${tokenNo}`, `Order: #${orderId || ""}`, width) + "\n";
  } else if (orderId) {
    out += `Order: #${orderId}\n`;
  }

  const now = new Date();
  const dateStr = now.toLocaleDateString();
  const timeStr = now.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  out += formatTwoColumns(`Date: ${dateStr}`, `Time: ${timeStr}`, width) + "\n";

  if (receiptDetails.roomNumber) {
    out += `Room: ${receiptDetails.roomNumber}${receiptDetails.roomGuestName ? ` (${receiptDetails.roomGuestName})` : ""}\n`;
  } else if (tableName || tableId) {
    out += `Table: ${tableName || tableId}\n`;
  }

  if (deliveryType) {
    out += `Order Type: ${deliveryType}\n`;
  }

  if (customer?.name && (printSettings.show_customer_details != 0 && printSettings.showCustomerDetails != 0)) {
    const grpTag = (customer.customer_group_name || receiptDetails.customer_group_name) ? ` [${customer.customer_group_name || receiptDetails.customer_group_name}]` : "";
    out += `Customer: ${customer.name}${grpTag} (${customerType || "Guest"})\n`;
  }

  // 3. Item List Header
  out += formatDivider("=", width) + "\n";
  out += formatTwoColumns("Item Description", "Amount", width) + "\n";
  out += formatDivider("-", width) + "\n";

  // 4. Cart Items
  cartItems.forEach((item) => {
    const title = item.title || item.item_title || "Item";
    const variantTitle = item.variant?.title ? ` (${item.variant.title})` : "";
    const fullTitle = `${title}${variantTitle}`;
    const qty = Number(item.quantity || 1);
    const price = Number(item.price || 0);
    const lineTotal = Number(item.total || (qty * price)).toFixed(2);

    out += ESCPOS.BOLD_ON;
    out += formatTwoColumns(fullTitle, `${currency}${lineTotal}`, width) + "\n";
    out += ESCPOS.BOLD_OFF;

    out += `  ${qty} x ${currency}${price.toFixed(2)}\n`;

    // Addons
    if (item.addons?.length > 0) {
      const addonNames = item.addons.map((a) => a.title || a.name).join(", ");
      out += `  + ${addonNames}\n`;
    }

    // Notes
    if (item.notes && (printSettings.show_notes != 0 && printSettings.showNotes != 0)) {
      out += `  * Note: ${item.notes}\n`;
    }
  });

  out += formatDivider("-", width) + "\n";

  // 5. Totals
  const totalItemsCount = (cartItems || []).reduce((sum, it) => sum + (Number(it?.quantity ?? it?.qty ?? 1) || 0), 0);
  out += formatTwoColumns("Total Items:", String(totalItemsCount), width) + "\n";
  out += formatTwoColumns("Subtotal:", `${currency}${Number(itemsTotal).toFixed(2)}`, width) + "\n";

  if (discountAmount > 0) {
    const discLabel = discountType === "percentage" ? `Discount (${discountValue}%):` : "Discount:";
    out += formatTwoColumns(discLabel, `-${currency}${Number(discountAmount).toFixed(2)}`, width) + "\n";
  }

  if (Array.isArray(appliedPromotions) && appliedPromotions.length > 0) {
    appliedPromotions.forEach(p => {
      const pLabel = p.promo_code ? `Promo (${p.promo_code}):` : `Promo: ${(p.title || 'Deal').substring(0, 16)}:`;
      out += formatTwoColumns(pLabel, `-${currency}${Number(p.discount_amount || 0).toFixed(2)}`, width) + "\n";
    });
  }

  const customerGroupDiscount = Number(receiptDetails.customer_group_discount || receiptDetails.customerGroupDiscountTotal || 0);
  if (customerGroupDiscount > 0) {
    const grpName = (receiptDetails.customer_group_name || receiptDetails.customerGroupName || "Group").substring(0, 16);
    out += formatTwoColumns(`${grpName} Disc:`, `-${currency}${customerGroupDiscount.toFixed(2)}`, width) + "\n";
  }

  if (loyaltyDiscountAmount > 0) {
    const lLabel = loyaltyPointsRedeemed > 0 ? `Loyalty (${loyaltyPointsRedeemed} pts):` : "Loyalty Reward:";
    out += formatTwoColumns(lLabel, `-${currency}${Number(loyaltyDiscountAmount).toFixed(2)}`, width) + "\n";
  }

  if (taxTotal > 0) {
    out += formatTwoColumns("Tax:", `${currency}${Number(taxTotal).toFixed(2)}`, width) + "\n";
  }

  if (serviceChargeTotal > 0) {
    out += formatTwoColumns("Service Charge:", `${currency}${Number(serviceChargeTotal).toFixed(2)}`, width) + "\n";
  }

  if (Number(receiptDetails.tip_amount || receiptDetails.tipAmount) > 0) {
    const tip = Number(receiptDetails.tip_amount || receiptDetails.tipAmount);
    out += formatTwoColumns("Server Tip:", `${currency}${tip.toFixed(2)}`, width) + "\n";
  }

  out += formatDivider("=", width) + "\n";

  // Grand Total
  out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_HEIGHT;
  out += formatTwoColumns("TOTAL:", `${currency}${Number(payableTotal).toFixed(2)}`, width) + "\n";
  out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;

  // Dual Currency Summary (Cambodia USD / KHR)
  const exchangeRate = dualTenderInfo?.exchangeRate || storeSettings?.exchange_rate_usd_to_khr || storeSettings?.exchangeRateUsdToKhr || 4100;
  const isBaseKHR = currency === '៛' || String(currency || '').toLowerCase() === 'khr';
  const totalInKHR = isBaseKHR ? Number(payableTotal) : Math.round(Number(payableTotal) * exchangeRate);
  const totalInUSD = isBaseKHR ? (Number(payableTotal) / exchangeRate) : Number(payableTotal);

  out += formatTwoColumns(
    isBaseKHR ? "Total (USD):" : "Total (KHR):",
    isBaseKHR ? `$${totalInUSD.toFixed(2)}` : `KHR ${totalInKHR.toLocaleString()}`,
    width
  ) + "\n";
  out += formatTwoColumns("Rate:", `1 USD = ${Number(exchangeRate).toLocaleString()} KHR`, width) + "\n";

  // 6. Payment Method & Dual Tender Breakdown
  if (paymentMethod) {
    out += formatDivider("-", width) + "\n";
    out += formatTwoColumns("Payment Method:", paymentMethod.toUpperCase(), width) + "\n";
    if (receiptDetails.billingTag) {
      out += formatTwoColumns("Billing Mode:", receiptDetails.billingTag, width) + "\n";
    }
  }

  if (dualTenderInfo) {
    if (Number(dualTenderInfo.tenderedUSD) > 0) {
      out += formatTwoColumns("Cash (USD):", `$${Number(dualTenderInfo.tenderedUSD).toFixed(2)}`, width) + "\n";
    }
    if (Number(dualTenderInfo.tenderedKHR) > 0) {
      out += formatTwoColumns("Cash (KHR):", `KHR ${Math.round(Number(dualTenderInfo.tenderedKHR)).toLocaleString()}`, width) + "\n";
    }
    if (Number(dualTenderInfo.changeTotalKHR) > 0 || Number(dualTenderInfo.changeTotalUSD) > 0) {
      if (dualTenderInfo.changeMode === 'MIXED' && Number(dualTenderInfo.changeBreakdownUSD) > 0) {
        const mixedChange = `$${Number(dualTenderInfo.changeBreakdownUSD).toFixed(2)} + ${Math.round(Number(dualTenderInfo.changeBreakdownKHR)).toLocaleString()}`;
        out += formatTwoColumns("Change:", mixedChange, width) + "\n";
      } else {
        out += formatTwoColumns("Change:", `KHR ${Math.round(Number(dualTenderInfo.changeTotalKHR)).toLocaleString()}`, width) + "\n";
      }
    }
  }

  // Pay Later: what is still owed, and a line for the customer to sign
  if (dualTenderInfo?.payLater) {
    out += formatDivider("=", width) + "\n";
    out += ESCPOS.ALIGN_CENTER + ESCPOS.BOLD_ON + "*** PAY LATER / ON ACCOUNT ***\n" + ESCPOS.BOLD_OFF + ESCPOS.ALIGN_LEFT;
    if (Number(dualTenderInfo.payLaterPaidNow) > 0) {
      out += formatTwoColumns("Paid now:", `${currency}${Number(dualTenderInfo.payLaterPaidNow).toFixed(2)}`, width) + "\n";
    }
    out += ESCPOS.BOLD_ON;
    out += formatTwoColumns("BALANCE DUE:", `${currency}${Number(dualTenderInfo.payLaterBalance || 0).toFixed(2)}`, width) + "\n";
    out += ESCPOS.BOLD_OFF;
    if (dualTenderInfo.payLaterDueDate) {
      out += formatTwoColumns("Due by:", dualTenderInfo.payLaterDueDate, width) + "\n";
    }
    out += "\n\n" + formatDivider("_", width) + "\n";
    out += ESCPOS.ALIGN_CENTER + `Customer signature${customer?.name ? ` (${customer.name})` : ""}\n` + ESCPOS.ALIGN_LEFT;
  }

  // Customer Loyalty Rewards Summary
  if (customer && (loyaltyPointsEarned > 0 || loyaltyPointsRedeemed > 0)) {
    out += formatDivider("-", width) + "\n";
    out += ESCPOS.ALIGN_CENTER;
    out += "--- CUSTOMER REWARDS ---\n";
    if (loyaltyPointsEarned > 0) {
      out += formatTwoColumns("Points Earned Today:", `+${loyaltyPointsEarned} pts`, width) + "\n";
    }
    if (loyaltyPointsRedeemed > 0) {
      out += formatTwoColumns("Points Redeemed:", `-${loyaltyPointsRedeemed} pts`, width) + "\n";
    }
  }

  // 7. Footer
  out += formatDivider("-", width) + "\n";
  out += ESCPOS.ALIGN_CENTER;
  if (printSettings.footer) {
    out += `${printSettings.footer}\n`;
  } else {
    out += "Thank you for dining with us!\nPlease visit again.\n";
  }

  // 8. Feed & Hardware Commands
  out += ESCPOS.FEED_LINES(3);

  if (autoCut) {
    out += ESCPOS.PAPER_CUT_FULL;
  }

  if (cashDrawerKick && isCash) {
    out += ESCPOS.DRAWER_KICK;
  }

  return stringToBytes(out);
}

/**
 * Build raw ESC/POS byte sequence for Kitchen Order Ticket (KOT / Token).
 */
export function buildKotEscPos(kotDetails) {
  const {
    cartItems = [],
    deliveryType = "Dine In",
    tableId,
    tableName,
    tokenNo,
    orderId,
    printSettings = {},
    waiterName,
    stationName,
  } = kotDetails;

  const width = (printSettings.page_format == 58 || printSettings.pageFormat == 58) ? 32 : DEFAULT_LINE_WIDTH;
  const autoCut = printSettings.autoCut !== undefined ? printSettings.autoCut : (printSettings.auto_cut !== 0);

  let out = ESCPOS.INIT;

  // 1. KOT Title
  out += ESCPOS.ALIGN_CENTER;
  out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_SIZE;
  out += stationName ? `*** KOT - ${stationName.toUpperCase()} ***\n` : "*** KITCHEN TICKET ***\n";
  out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;
  if (kotDetails.ticketBanner) {
    // GS B n: reverse (white on black) printing for the action banner.
    out += "\x1DB\x01" + ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_SIZE;
    out += ` ${String(kotDetails.ticketBanner).toUpperCase()} \n`;
    out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL + "\x1DB\x00";
  }

  // 2. High-Visibility Token & Table Header
  out += formatDivider("=", width) + "\n";
  if (tokenNo) {
    out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_SIZE;
    out += `TOKEN: #${tokenNo}\n`;
    out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;
  }
  if (kotDetails.deliveryAppLabel) {
    out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_SIZE;
    out += `${String(kotDetails.deliveryAppLabel).toUpperCase()}\n`;
    out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;
  }
  if (kotDetails.roomNumber) {
    out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_SIZE;
    out += `ROOM: ${kotDetails.roomNumber}\n`;
    out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;
    if (kotDetails.roomGuestName) out += `Guest: ${kotDetails.roomGuestName}\n`;
    if (kotDetails.roomServiceNote) out += ESCPOS.BOLD_ON + `Deliver: ${kotDetails.roomServiceNote}\n` + ESCPOS.BOLD_OFF;
  } else if (tableName || tableId) {
    out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_HEIGHT;
    out += `TABLE: ${tableName || tableId}\n`;
    out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;
  }

  // Allergen warning (from menu item tags), white on black
  const kotAllergens = collectAllergens(cartItems);
  if (kotAllergens.length > 0) {
    out += "\x1DB\x01" + ESCPOS.BOLD_ON;
    out += ` CONTAINS: ${kotAllergens.map((a) => a.label.toUpperCase()).join(", ")} \n`;
    out += ESCPOS.BOLD_OFF + "\x1DB\x00";
  }

  out += ESCPOS.ALIGN_LEFT;
  out += formatDivider("-", width) + "\n";

  const now = new Date();
  const timeStr = now.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
  out += formatTwoColumns(`Type: ${deliveryType}`, `Time: ${timeStr}`, width) + "\n";
  if (orderId) {
    out += `Order Ref: #${orderId}\n`;
  }
  if (waiterName) {
    out += `Server: ${waiterName}\n`;
  }
  if (kotDetails.billingTag) {
    out += `Billing: [${kotDetails.billingTag}]\n`;
  }

  out += formatDivider("=", width) + "\n";
  out += formatTwoColumns("QTY  ITEM DESCRIPTION", "", width) + "\n";
  out += formatDivider("-", width) + "\n";

  // 3. Items
  cartItems.forEach((item) => {
    const qty = Number(item.quantity || 1);
    const title = item.title || item.item_title || "Item";
    const variantTitle = item.variant?.title ? ` - ${item.variant.title}` : "";
    const station = item.kitchen_station_name || item.effective_kitchen_station_name;
    const stationTag = station ? ` [${station}]` : "";
    const seatTag = item.seat || item.seat_no ? ` [S${item.seat || item.seat_no}]` : "";
    const itemHeader = `${qty}x  ${title}${variantTitle}${stationTag}${seatTag}`;

    out += ESCPOS.BOLD_ON + ESCPOS.TEXT_DOUBLE_HEIGHT;
    out += `${itemHeader}\n`;
    out += ESCPOS.BOLD_OFF + ESCPOS.TEXT_NORMAL;

    // Addons
    if (item.addons?.length > 0) {
      const addonNames = item.addons.map((a) => a.title || a.name).join(", ");
      out += `    + ${addonNames}\n`;
    }

    // Notes
    if (item.notes) {
      out += ESCPOS.BOLD_ON;
      out += `    >> NOTE: ${item.notes}\n`;
      out += ESCPOS.BOLD_OFF;
    }
    out += "\n";
  });

  out += formatDivider("=", width) + "\n";
  out += ESCPOS.ALIGN_CENTER;
  out += `*** END OF TICKET ***\n`;

  out += ESCPOS.FEED_LINES(3);

  if (autoCut) {
    out += ESCPOS.PAPER_CUT_FULL;
  }

  return stringToBytes(out);
}

/**
 * Dispatch ESC/POS buffer directly to RawBT on Android tablet.
 * Primary method: WebSocket ws://127.0.0.1:40213 (background silent print).
 * Fallback method: Android Intent URI scheme rawbt:data:application/octet-stream;base64,...
 */
export async function sendToRawBT(bytes) {
  const base64 = bytesToBase64(bytes);

  return new Promise((resolve, reject) => {
    let ws = null;
    let isFinished = false;

    const timeout = setTimeout(() => {
      if (!isFinished) {
        isFinished = true;
        if (ws) {
          try { ws.close(); } catch (_) {}
        }
        // Fallback to Intent URI
        fallbackToIntent(base64);
        resolve({ success: true, method: "intent_fallback" });
      }
    }, 1200);

    try {
      ws = new WebSocket("ws://127.0.0.1:40213");
      ws.binaryType = "arraybuffer";

      ws.onopen = () => {
        try {
          ws.send(bytes.buffer);
          setTimeout(() => {
            if (!isFinished) {
              isFinished = true;
              clearTimeout(timeout);
              try { ws.close(); } catch (_) {}
              resolve({ success: true, method: "websocket" });
            }
          }, 200);
        } catch (sendErr) {
          if (!isFinished) {
            isFinished = true;
            clearTimeout(timeout);
            fallbackToIntent(base64);
            resolve({ success: true, method: "intent_fallback" });
          }
        }
      };

      ws.onerror = () => {
        if (!isFinished) {
          isFinished = true;
          clearTimeout(timeout);
          try { ws.close(); } catch (_) {}
          fallbackToIntent(base64);
          resolve({ success: true, method: "intent_fallback" });
        }
      };
    } catch (e) {
      if (!isFinished) {
        isFinished = true;
        clearTimeout(timeout);
        fallbackToIntent(base64);
        resolve({ success: true, method: "intent_fallback" });
      }
    }
  });
}

/**
 * Android Intent URI scheme trigger for RawBT.
 */
function fallbackToIntent(base64) {
  const intentUri = `rawbt:data:application/octet-stream;base64,${base64}`;
  
  // Use a hidden iframe to prevent the current web page from navigating away
  let iframe = document.getElementById("rawbt_print_frame");
  if (!iframe) {
    iframe = document.createElement("iframe");
    iframe.id = "rawbt_print_frame";
    iframe.style.display = "none";
    document.body.appendChild(iframe);
  }
  iframe.src = intentUri;
}

/**
 * Generate and send a sample test print (80mm) to verify RawBT and printer connectivity.
 */
export async function testPrint80mm(storeSettings = {}, printSettings = {}) {
  const sampleDetails = {
    cartItems: [
      {
        title: "Test Burger (80mm Thermal)",
        quantity: 2,
        price: 8.5,
        total: 17.0,
        notes: "Direct ESC/POS test print",
      },
      {
        title: "Cold Brew Coffee",
        quantity: 1,
        price: 4.5,
        total: 4.5,
      },
    ],
    deliveryType: "Dine In",
    customerType: "Walk-in",
    customer: { name: "Test Customer" },
    tableId: "01",
    tableName: "Table 1",
    storeSettings: {
      store_name: storeSettings.store_name || "BONG POS TEST STORE",
      address: storeSettings.address || "123 Restaurant Avenue, Suite 100",
      phone: storeSettings.phone || "+1 234 567 8900",
      email: storeSettings.email || "hello@restaurant.com",
    },
    printSettings: {
      ...printSettings,
      page_format: 80,
    },
    itemsTotal: 21.5,
    discountAmount: 1.5,
    taxTotal: 1.6,
    payableTotal: 21.6,
    tokenNo: "88",
    orderId: "TEST-001",
    paymentMethod: "Cash",
    currency: "$",
  };

  const bytes = buildReceiptEscPos(sampleDetails);
  return await sendToRawBT(bytes);
}
