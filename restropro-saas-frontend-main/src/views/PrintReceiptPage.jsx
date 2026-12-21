import React, { useEffect, useState } from 'react'
import QRCode from 'qrcode'
import { getDetailsForReceiptPrint } from '../helpers/ReceiptHelper'
import { getImageURL } from "../helpers/ImageHelper";
import { useTranslation } from "react-i18next";

export default function PrintReceiptPage() {
  const { t } = useTranslation();
  const receiptDetails = getDetailsForReceiptPrint();
  const [qrDataUrl, setQrDataUrl] = useState("");

  const onlineReceiptUrl =
    receiptDetails?.publicReceiptUrl ||
    (receiptDetails?.public_token ? `${window.location.origin}/r/${receiptDetails.public_token}` : null);

  useEffect(() => {
    let active = true;
    if (!onlineReceiptUrl) {
      setQrDataUrl("");
      return;
    }
    QRCode.toDataURL(onlineReceiptUrl, { width: 180, margin: 1 })
      .then((url) => {
        if (active) setQrDataUrl(url);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, [onlineReceiptUrl]);

  if (!receiptDetails) {
    return <div className="p-4 text-center">No receipt data found.</div>;
  }

  const {
    cartItems = [],
    deliveryType,
    customerType,
    customer,
    tableId,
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
    billingTag,
    currency = "$",
    dualTenderInfo = null,
    loyaltyPointsRedeemed = 0,
    loyaltyDiscountAmount = 0,
    loyaltyPointsEarned = 0,
  } = receiptDetails;

  const {
    store_name,
    address,
    phone,
    email,
    store_image: storeImage,
  } = storeSettings;

  const {
    page_format,
    header,
    footer,
    show_notes,
    show_store_details,
    show_customer_details,
    print_token,
  } = printSettings;

  const pageFormat = page_format || 80;

  // Dual Currency calculations (Cambodia USD & KHR)
  const exchangeRate = dualTenderInfo?.exchangeRate || storeSettings?.exchange_rate_usd_to_khr || storeSettings?.exchangeRateUsdToKhr || 4100;
  const isBaseKHR = currency === '៛' || String(currency).toLowerCase() === 'khr';
  const totalInKHR = isBaseKHR ? Number(payableTotal) : Math.round(Number(payableTotal) * exchangeRate);
  const totalInUSD = isBaseKHR ? (Number(payableTotal) / exchangeRate) : Number(payableTotal);

  return (
    <div className={`w-[${pageFormat}mm] font-sans px-2 bg-white text-black`}>

      {show_store_details == 1 ? <>
        {storeImage && (
          <img
            src={getImageURL(storeImage)}
            className='w-12 h-12 mx-auto filter grayscale mt-2 rounded-xl'
            alt="Store Image"
          />
        )}
        <p className="text-center mt-2 text-xs leading-relaxed">
          <span className="font-bold text-sm">{store_name}</span><br/>
          {address}<br/>
          {t("print_receipt.phone")}: {phone}, {t("print_receipt.email")}: {email}<br/>
        </p>
      </> : null}

      {header && (
        <div>
          <div className="border-b border-dashed"></div>
          <p className='my-2 text-center text-xs'>{header}</p>
        </div>
      )}

      {show_customer_details == 1 ? (
        <>
          <div className="border-b border-dashed"></div>
          <p className='text-center text-xs mt-1'>
            {customerType}{customer && <span>, {customer?.name}</span>}
            {(customer?.customer_group_name || receiptDetails.customer_group_name || receiptDetails.customerGroupName) && (
              <span className="font-semibold"> [{customer?.customer_group_name || receiptDetails.customer_group_name || receiptDetails.customerGroupName}]</span>
            )}
          </p>
          <p className='mt-0.5 text-xs'>{t("print_receipt.order_type")}: {deliveryType}</p>
        </>
      ) : null}

      {paymentMethod && (
        <>
          <div className="border-b border-dashed"></div>
          <p className='mt-1 text-xs'>{t("print_receipt.payment_method")}: <span className="font-semibold uppercase">{paymentMethod}</span></p>
          {billingTag && (
            <p className='text-xs font-semibold text-gray-700'>[{billingTag}]</p>
          )}
        </>
      )}

      <div className="border-b border-dashed mt-2"></div>
      <p className="text-xs">{t("print_receipt.receipt_no")}: {tokenNo}-{new Date().toISOString().substring(0,10)}</p>
      <p className="text-xs">{new Date().toLocaleString()}</p>

      <div className="border-b border-dashed mt-2"></div>
      {cartItems.map((cartItem, index) => {
        const { title, quantity, notes, price, addons, addons_ids, variant } = cartItem;

        return (
          <div key={index} className='w-full my-1 text-xs'>
            <p className="font-semibold">{title} {variant && <span>- {variant.title}</span>}</p>
            {addons_ids?.length > 0 && (
              <p className='text-[11px] text-gray-600'>{t("print_receipt.addons")}: {
                addons_ids.map((addonId) => {
                  const addon = addons?.find((a) => a.id == addonId);
                  return addon?.title || addon?.name || "";
                }).filter(Boolean).join(", ")
              }</p>
            )}
            {(show_notes == 1 && notes) ? <p className='mb-1 text-[11px] text-gray-500 italic'>{t("print_receipt.notes")}: {notes}</p> : null}
            <div className='flex justify-between w-full font-mono text-xs'>
              <p>{quantity}x {currency}{Number(price).toFixed(2)}</p>
              <p className='text-end'>{currency}{Number(quantity * price).toFixed(2)}</p>
            </div>
          </div>
        );
      })}
      <div className="border-b border-dashed mt-2"></div>

      <div className="flex justify-between text-xs py-0.5">
        <p>{t("print_receipt.total_items", "Total Items")}: </p>
        <p className="font-mono">
          {(cartItems || []).reduce((sum, it) => sum + (Number(it?.quantity ?? it?.qty ?? 1) || 0), 0)}
        </p>
      </div>
      <div className="flex justify-between text-xs py-0.5">
        <p>{t("print_receipt.subtotal")}: </p>
        <p className="font-mono">{currency}{Number(itemsTotal).toFixed(2)}</p>
      </div>
      {Number(discountAmount || 0) > 0 && (
        <div className="flex justify-between text-xs py-0.5">
          <p>
            {t("print_receipt.discount", "Discount")}
            {discountType === 'percentage' && discountValue ? ` (${discountValue}%)` : ''}:
          </p>
          <p className="font-mono">-{currency}{Number(discountAmount).toFixed(2)}</p>
        </div>
      )}
      {Number(promotionDiscountTotal || 0) > 0 && (
        <div className="flex justify-between text-xs py-0.5">
          <p>{t("pos.promotions", "Promotions")}: </p>
          <p className="font-mono">-{currency}{Number(promotionDiscountTotal).toFixed(2)}</p>
        </div>
      )}
      {Number(receiptDetails.customer_group_discount || receiptDetails.customerGroupDiscountTotal || 0) > 0 && (
        <div className="flex justify-between text-xs py-0.5">
          <p>
            {receiptDetails.customer_group_name || receiptDetails.customerGroupName
              ? `${receiptDetails.customer_group_name || receiptDetails.customerGroupName} (${t("pos.customer_group_discount", "Group Discount")})`
              : t("pos.customer_group_discount", "Group Discount")}:
          </p>
          <p className="font-mono">-{currency}{Number(receiptDetails.customer_group_discount || receiptDetails.customerGroupDiscountTotal).toFixed(2)}</p>
        </div>
      )}
      {Number(loyaltyDiscountAmount || 0) > 0 && (
        <div className="flex justify-between text-xs py-0.5 font-semibold text-emerald-800">
          <p>⭐ Loyalty ({loyaltyPointsRedeemed} pts):</p>
          <p className="font-mono">-{currency}{Number(loyaltyDiscountAmount).toFixed(2)}</p>
        </div>
      )}
      {Number(taxTotal || 0) > 0 && (
        <div className="flex justify-between text-xs py-0.5">
          <p>{t("print_receipt.tax")}: </p>
          <p className="font-mono">{currency}{Number(taxTotal).toFixed(2)}</p>
        </div>
      )}
      {Number(serviceChargeTotal || 0) > 0 && (
        <div className="flex justify-between text-xs py-0.5">
          <p>{t("print_receipt.service_charge")}: </p>
          <p className="font-mono">{currency}{Number(serviceChargeTotal).toFixed(2)}</p>
        </div>
      )}
      {Number(receiptDetails.tip_amount || receiptDetails.tipAmount || 0) > 0 && (
        <div className="flex justify-between text-xs py-0.5 text-emerald-800 font-semibold">
          <p>Server Tip: </p>
          <p className="font-mono">+{currency}{Number(receiptDetails.tip_amount || receiptDetails.tipAmount).toFixed(2)}</p>
        </div>
      )}

      {/* Primary Grand Total */}
      <div className="border-t border-dashed mt-2 pt-2">
        <div className="flex justify-between text-base font-black">
          <p>{t("print_receipt.total")}: </p>
          <p className="font-mono">{isBaseKHR ? `៛${Math.round(totalInKHR).toLocaleString()}` : `$${totalInUSD.toFixed(2)}`}</p>
        </div>

        {/* Dual Converted Total & Exchange Rate */}
        <div className="flex justify-between text-xs font-bold text-gray-700 mt-1">
          <p>{isBaseKHR ? "Total in USD:" : "Total in Riel (៛):"}</p>
          <p className="font-mono">{isBaseKHR ? `$${totalInUSD.toFixed(2)}` : `៛${Math.round(totalInKHR).toLocaleString()}`}</p>
        </div>

        <div className="flex justify-between text-[11px] text-gray-500 mt-0.5">
          <p>Exchange Rate:</p>
          <p className="font-mono">1 USD = ៛{Number(exchangeRate).toLocaleString()}</p>
        </div>
      </div>

      {/* Dual Cash Tender & Change Breakdown */}
      {dualTenderInfo && (
        <div className="border-t border-dashed mt-2 pt-2 text-xs space-y-1">
          <div className="font-bold uppercase tracking-wider text-[10px] text-gray-500">Cash Tender & Change</div>
          {Number(dualTenderInfo.tenderedUSD) > 0 && (
            <div className="flex justify-between text-xs">
              <p>Cash Tendered (USD):</p>
              <p className="font-mono font-medium">${Number(dualTenderInfo.tenderedUSD).toFixed(2)}</p>
            </div>
          )}
          {Number(dualTenderInfo.tenderedKHR) > 0 && (
            <div className="flex justify-between text-xs">
              <p>Cash Tendered (KHR):</p>
              <p className="font-mono font-medium">៛{Math.round(Number(dualTenderInfo.tenderedKHR)).toLocaleString()}</p>
            </div>
          )}
          {(Number(dualTenderInfo.changeTotalKHR) > 0 || Number(dualTenderInfo.changeTotalUSD) > 0) && (
            <div className="flex justify-between font-bold text-xs pt-1 border-t border-dotted">
              <p>Change Due:</p>
              <p className="font-mono">
                {dualTenderInfo.changeMode === 'MIXED' && Number(dualTenderInfo.changeBreakdownUSD) > 0
                  ? `$${Number(dualTenderInfo.changeBreakdownUSD).toFixed(2)} + ៛${Math.round(Number(dualTenderInfo.changeBreakdownKHR)).toLocaleString()}`
                  : `៛${Math.round(Number(dualTenderInfo.changeTotalKHR)).toLocaleString()}`}
              </p>
            </div>
          )}
        </div>
      )}

      {/* Pay Later: what is still owed, and a line for the customer to sign */}
      {dualTenderInfo?.payLater && (
        <div className="border-t-2 border-black mt-2 pt-2 text-xs space-y-1">
          <p className="text-center font-bold uppercase tracking-wider">*** Pay Later / On Account ***</p>
          {Number(dualTenderInfo.payLaterPaidNow) > 0 && (
            <div className="flex justify-between">
              <p>Paid now:</p>
              <p className="font-mono">{currency}{Number(dualTenderInfo.payLaterPaidNow).toFixed(2)}</p>
            </div>
          )}
          <div className="flex justify-between font-bold text-sm">
            <p>BALANCE DUE:</p>
            <p className="font-mono">{currency}{Number(dualTenderInfo.payLaterBalance || 0).toFixed(2)}</p>
          </div>
          {dualTenderInfo.payLaterDueDate && (
            <div className="flex justify-between">
              <p>Due by:</p>
              <p className="font-mono">{dualTenderInfo.payLaterDueDate}</p>
            </div>
          )}
          <p className="pt-6 border-b border-black"></p>
          <p className="text-center text-[10px]">Customer signature{customer?.name ? ` (${customer.name})` : ""}</p>
        </div>
      )}

      {customer && (Number(loyaltyPointsEarned || 0) > 0 || Number(loyaltyPointsRedeemed || 0) > 0) && (
        <div className="border-t border-dashed mt-2 pt-2 text-xs text-center space-y-0.5">
          <p className="font-bold uppercase tracking-wider text-[10px] text-gray-600">⭐ Customer Rewards ⭐</p>
          {Number(loyaltyPointsEarned || 0) > 0 && (
            <p className="font-mono">Points Earned: <span className="font-bold">+{loyaltyPointsEarned} pts</span></p>
          )}
          {Number(loyaltyPointsRedeemed || 0) > 0 && (
            <p className="font-mono">Points Redeemed: <span className="font-bold">-{loyaltyPointsRedeemed} pts</span></p>
          )}
        </div>
      )}

      <div className="border-b border-dashed mt-2"></div>

      {footer && (
        <div className='my-2'>
          <p className='my-2 text-center text-xs'>{footer}</p>
        </div>
      )}

      {qrDataUrl && (
        <div className='border-t border-dashed mt-2 pt-3 pb-1 text-center'>
          <img
            src={qrDataUrl}
            alt="Online Receipt QR"
            className="w-28 h-28 mx-auto"
          />
          <p className="text-[10px] font-semibold text-gray-600 mt-1">
            {t("print_receipt.scan_online_receipt", "Scan to view receipt online")}
          </p>
        </div>
      )}

      {print_token == 1 && tokenNo ? (
        <div className='border-t border-dashed mt-4 py-8 text-center bg-white'>
          <p className="text-xs font-semibold uppercase tracking-wider">{t("print_receipt.token_no")}</p>
          <div className="w-20 h-20 mx-auto mt-2 border-black border-2 text-black flex items-center justify-center font-bold text-3xl rounded-full">
            {tokenNo}
          </div>
        </div>
      ) : null}

    </div>
  )
}
