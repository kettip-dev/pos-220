import 'cart_models.dart' show AppliedDiscount;

class CustomerProfile {
  final String phone;
  final String name;
  final String? email;

  CustomerProfile({required this.phone, required this.name, this.email});

  /// The server's stand-in names mean the customer has not told us theirs.
  bool get hasName => name.isNotEmpty && name != 'Mobile Customer' && name != 'Guest';

  factory CustomerProfile.fromJson(Map<String, dynamic> json) => CustomerProfile(
        phone: (json['phone'] ?? '').toString(),
        name: (json['name'] ?? 'Guest').toString(),
        email: json['email']?.toString(),
      );
}

class CustomerAddress {
  final int? id;
  final String label;
  final String addressText;
  final String? landmarkNote;
  final double lat;
  final double lng;
  final bool isDefault;

  CustomerAddress({
    this.id,
    required this.label,
    required this.addressText,
    this.landmarkNote,
    required this.lat,
    required this.lng,
    this.isDefault = false,
  });

  factory CustomerAddress.fromJson(Map<String, dynamic> json) => CustomerAddress(
        id: (json['id'] as num?)?.toInt(),
        label: (json['label'] ?? 'Home').toString(),
        addressText: (json['address_text'] ?? '').toString(),
        landmarkNote: json['landmark_note']?.toString(),
        lat: (json['lat'] as num?)?.toDouble() ?? 0,
        lng: (json['lng'] as num?)?.toDouble() ?? 0,
        isDefault: json['is_default'] == true,
      );

  Map<String, dynamic> toJson() => {
        'label': label,
        'address_text': addressText,
        'landmark_note': landmarkNote,
        'lat': lat,
        'lng': lng,
        'is_default': isDefault,
      };
}

class PaymentSession {
  final String provider;
  final String mode;
  final String providerRef;
  final double amount;
  final String currency;
  final String? qrString;
  final String? qrImage;
  final String? abapayDeeplink;
  final String? checkoutUrl;
  final String? expiresAt;
  final bool canSimulateConfirm;

  PaymentSession({
    required this.provider,
    required this.mode,
    required this.providerRef,
    required this.amount,
    required this.currency,
    this.qrString,
    this.qrImage,
    this.abapayDeeplink,
    this.checkoutUrl,
    this.expiresAt,
    this.canSimulateConfirm = false,
  });

  factory PaymentSession.fromJson(Map<String, dynamic> json) => PaymentSession(
        provider: (json['provider'] ?? 'aba_payway').toString(),
        mode: (json['mode'] ?? 'sandbox_simulated').toString(),
        providerRef: (json['providerRef'] ?? '').toString(),
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
        currency: (json['currency'] ?? 'USD').toString(),
        qrString: json['qrString']?.toString(),
        qrImage: json['qrImage']?.toString(),
        abapayDeeplink: json['abapayDeeplink']?.toString(),
        checkoutUrl: json['checkoutUrl']?.toString(),
        expiresAt: json['expiresAt']?.toString(),
        canSimulateConfirm: json['canSimulateConfirm'] == true,
      );
}

class OnlineOrderItem {
  final int id;
  final int itemId;
  final int? variantId;
  final List<int> addonIds;
  final String itemTitle;
  final String? variantTitle;
  final double unitPrice;
  final int quantity;
  final double lineTotal;
  final List<String> addonTitles;
  final List<int> comboOptionIds;
  final List<String> comboTitles;
  final String? notes;

  OnlineOrderItem({
    required this.id,
    required this.itemId,
    this.variantId,
    this.addonIds = const [],
    required this.itemTitle,
    this.variantTitle,
    required this.unitPrice,
    required this.quantity,
    required this.lineTotal,
    this.addonTitles = const [],
    this.comboOptionIds = const [],
    this.comboTitles = const [],
    this.notes,
  });

  String get choices => [if (variantTitle != null) variantTitle!, ...comboTitles, ...addonTitles].join(', ');

  factory OnlineOrderItem.fromJson(Map<String, dynamic> json) => OnlineOrderItem(
        id: (json['id'] as num?)?.toInt() ?? 0,
        itemId: (json['item_id'] as num?)?.toInt() ?? 0,
        variantId: (json['variant_id'] as num?)?.toInt(),
        addonIds: ((json['addons'] as List?) ?? [])
            .whereType<Map>()
            .map((a) => (a['id'] as num?)?.toInt() ?? 0)
            .toList(),
        itemTitle: (json['item_title'] ?? '').toString(),
        variantTitle: json['variant_title']?.toString(),
        unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0,
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
        lineTotal: (json['line_total'] as num?)?.toDouble() ?? 0,
        addonTitles: ((json['addons'] as List?) ?? [])
            .map((a) => a is Map ? (a['title'] ?? '').toString() : a.toString())
            .where((t) => t.isNotEmpty)
            .toList(),
        comboOptionIds: ((json['combo'] as List?) ?? [])
            .whereType<Map>()
            .map((c) => (c['option_id'] as num?)?.toInt() ?? 0)
            .toList(),
        comboTitles: ((json['combo'] as List?) ?? []).whereType<Map>().map((c) => '${c['title']}').toList(),
        notes: json['notes']?.toString(),
      );
}

class OnlineOrder {
  final int id;
  final String orderNumber;
  final String fulfillmentType; // pickup | delivery
  final String scheduleType; // asap | scheduled
  final DateTime? scheduledFor;
  final String status;
  final int? etaMinutes;
  final String? driverName;
  final String? driverPhone;
  final CustomerAddress? deliveryAddress;
  final double? distanceKm;
  final double deliveryFee;
  final double subtotal;
  final double taxTotal;
  final List<AppliedDiscount> discounts;
  final double groupDiscount;
  final double pointsDiscount;
  final int pointsUsed;
  final int pointsEarned;
  final double grandTotal;
  final String paymentMethod;
  final String paymentStatus;
  final String? rejectionReason;
  final DateTime? createdAt;
  final List<OnlineOrderItem> items;
  final PaymentSession? paymentPayload;
  final String? notes;

  /// 1 to 5 stars from the customer; null until they rate it.
  final int? rating;
  final String? ratingComment;

  /// Branch the order was placed at (order history covers every branch).
  final String? storeCode;
  final String? storeName;

  static const _finished = {'delivered', 'completed', 'rejected', 'cancelled'};
  bool get isActive => !_finished.contains(status);
  bool get isStopped => status == 'rejected' || status == 'cancelled';
  bool get canRate => (status == 'delivered' || status == 'completed') && rating == null;
  bool get isDelivery => fulfillmentType == 'delivery';

  /// Only before the restaurant accepts it, and before any money moved.
  bool get canCancel => status == 'pending_approval' && paymentStatus != 'paid';

  OnlineOrder({
    required this.id,
    required this.orderNumber,
    required this.fulfillmentType,
    required this.scheduleType,
    this.scheduledFor,
    required this.status,
    this.etaMinutes,
    this.driverName,
    this.driverPhone,
    this.deliveryAddress,
    this.distanceKm,
    required this.deliveryFee,
    required this.subtotal,
    required this.taxTotal,
    this.discounts = const [],
    this.groupDiscount = 0,
    this.pointsDiscount = 0,
    this.pointsUsed = 0,
    this.pointsEarned = 0,
    required this.grandTotal,
    required this.paymentMethod,
    required this.paymentStatus,
    this.rejectionReason,
    this.createdAt,
    required this.items,
    this.paymentPayload,
    this.notes,
    this.rating,
    this.ratingComment,
    this.storeCode,
    this.storeName,
  });

  factory OnlineOrder.fromJson(Map<String, dynamic> json) => OnlineOrder(
        id: (json['id'] as num?)?.toInt() ?? 0,
        orderNumber: (json['order_number'] ?? '').toString(),
        fulfillmentType: (json['fulfillment_type'] ?? 'pickup').toString(),
        scheduleType: (json['schedule_type'] ?? 'asap').toString(),
        scheduledFor: json['scheduled_for'] != null
            ? DateTime.tryParse(json['scheduled_for'].toString())
            : null,
        status: (json['status'] ?? 'pending_approval').toString(),
        etaMinutes: (json['eta_minutes'] as num?)?.toInt(),
        driverName: json['driver_name']?.toString(),
        driverPhone: json['driver_phone']?.toString(),
        deliveryAddress: json['delivery_address'] is Map<String, dynamic>
            ? CustomerAddress.fromJson(json['delivery_address'] as Map<String, dynamic>)
            : null,
        distanceKm: (json['distance_km'] as num?)?.toDouble(),
        deliveryFee: (json['delivery_fee'] as num?)?.toDouble() ?? 0,
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxTotal: (json['tax_total'] as num?)?.toDouble() ?? 0,
        discounts: AppliedDiscount.list(json['applied_promotions']),
        groupDiscount: (json['group_discount'] as num?)?.toDouble() ?? 0,
        pointsDiscount: (json['points_discount'] as num?)?.toDouble() ?? 0,
        pointsUsed: (json['points_redeemed'] as num?)?.toInt() ?? 0,
        pointsEarned: (json['points_earned'] as num?)?.toInt() ?? 0,
        grandTotal: (json['grand_total'] as num?)?.toDouble() ?? 0,
        paymentMethod: (json['payment_method'] ?? 'cod').toString(),
        paymentStatus: (json['payment_status'] ?? 'unpaid').toString(),
        rejectionReason: json['rejection_reason']?.toString(),
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'].toString())
            : null,
        items: ((json['items'] as List?) ?? [])
            .map((e) => OnlineOrderItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        paymentPayload: json['payment_payload'] is Map<String, dynamic>
            ? PaymentSession.fromJson(json['payment_payload'] as Map<String, dynamic>)
            : null,
        notes: json['notes']?.toString(),
        rating: (json['rating'] as num?)?.toInt(),
        ratingComment: json['rating_comment']?.toString(),
        storeCode: json['store_code']?.toString(),
        storeName: json['store_name']?.toString(),
      );
}

/// Where the sign-in code went.
class OtpRequest {
  final String channel; // telegram | sms | dev
  final int resendInSeconds;

  /// Filled only by a development server, where nothing is really sent.
  final String? devCode;

  OtpRequest.fromJson(Map<String, dynamic> json)
      : channel = (json['channel'] ?? 'telegram').toString(),
        resendInSeconds = (json['resendInSeconds'] as num?)?.toInt() ?? 60,
        devCode = json['devOtp']?.toString();
}
