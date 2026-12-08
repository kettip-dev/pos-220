class StoreInitResponse {
  final StoreInfo store;
  final OrderingConfig ordering;
  final List<MenuCategory> categories;
  final List<MenuItemModel> menuItems;
  final String imageBaseUrl;

  StoreInitResponse({
    required this.store,
    required this.ordering,
    required this.categories,
    required this.menuItems,
    required this.imageBaseUrl,
  });

  factory StoreInitResponse.fromJson(Map<String, dynamic> json, String apiBaseUrl) {
    final storage = json['imageStorage'] as Map<String, dynamic>?;
    final publicUrl = storage?['mode'] == 'cloud' && storage?['publicUrl'] != null
        ? storage!['publicUrl'].toString().replaceAll(RegExp(r'/$'), '')
        : '${apiBaseUrl.replaceAll(RegExp(r'/$'), '')}/public';

    return StoreInitResponse(
      store: StoreInfo.fromJson(json['store'] as Map<String, dynamic>),
      ordering: OrderingConfig.fromJson(json['ordering'] as Map<String, dynamic>),
      categories: ((json['categories'] as List?) ?? [])
          .map((e) => MenuCategory.fromJson(e as Map<String, dynamic>))
          .toList(),
      menuItems: ((json['menuItems'] as List?) ?? [])
          .map((e) => MenuItemModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      imageBaseUrl: publicUrl,
    );
  }

  String? resolveImageUrl(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return null;
    if (rawPath.startsWith('http://') || rawPath.startsWith('https://')) return rawPath;
    final clean = rawPath.startsWith('/') ? rawPath.substring(1) : rawPath;
    return '$imageBaseUrl/$clean';
  }
}

class StoreInfo {
  final int tenantId;
  final String storeCode;
  final String name;
  final String address;
  final String phone;
  final String? logo;
  final String currency;
  final double exchangeRateUsdToKhr;
  final String brandPrimaryColor;
  final String? bannerUrl;
  final double? storeLat;
  final double? storeLng;

  StoreInfo({
    required this.tenantId,
    required this.storeCode,
    required this.name,
    required this.address,
    required this.phone,
    required this.logo,
    required this.currency,
    required this.exchangeRateUsdToKhr,
    required this.brandPrimaryColor,
    this.bannerUrl,
    required this.storeLat,
    required this.storeLng,
  });

  factory StoreInfo.fromJson(Map<String, dynamic> json) => StoreInfo(
        tenantId: (json['tenant_id'] as num?)?.toInt() ?? 0,
        storeCode: (json['store_code'] ?? '').toString(),
        name: (json['name'] ?? 'Restaurant').toString(),
        address: (json['address'] ?? '').toString(),
        phone: (json['phone'] ?? '').toString(),
        logo: json['logo']?.toString(),
        currency: (json['currency'] ?? 'USD').toString(),
        exchangeRateUsdToKhr: (json['exchange_rate_usd_to_khr'] as num?)?.toDouble() ?? 4100,
        brandPrimaryColor: (json['brand_primary_color'] ?? '#E11D48').toString(),
        bannerUrl: (json['brand_banner_url']?.toString().trim().isEmpty ?? true)
            ? null
            : json['brand_banner_url'].toString(),
        storeLat: (json['store_lat'] as num?)?.toDouble(),
        storeLng: (json['store_lng'] as num?)?.toDouble(),
      );
}

class OrderingConfig {
  final bool isEnabled;
  final bool isPaused;
  final String? pauseReason;
  final bool isOpenNow;
  final bool canOrderAsap;
  final bool canSchedule;
  final String? closedMessage;
  final bool pickupEnabled;
  final bool deliveryEnabled;
  final int prepTimeMinutes;
  final double maxDeliveryRadiusKm;
  final double minOrderAmount;
  final bool codEnabled;
  final bool onlinePaymentEnabled;
  final String paymentProvider;
  final bool paymentSandbox;
  final List<DeliveryFeeTier> deliveryFeeTiers;
  final List<ScheduledSlot> scheduledSlots;

  OrderingConfig({
    required this.isEnabled,
    required this.isPaused,
    required this.pauseReason,
    required this.isOpenNow,
    required this.canOrderAsap,
    required this.canSchedule,
    required this.closedMessage,
    required this.pickupEnabled,
    required this.deliveryEnabled,
    required this.prepTimeMinutes,
    required this.maxDeliveryRadiusKm,
    required this.minOrderAmount,
    required this.codEnabled,
    required this.onlinePaymentEnabled,
    required this.paymentProvider,
    required this.paymentSandbox,
    required this.deliveryFeeTiers,
    required this.scheduledSlots,
  });

  factory OrderingConfig.fromJson(Map<String, dynamic> json) => OrderingConfig(
        isEnabled: json['isEnabled'] == true,
        isPaused: json['isPaused'] == true,
        pauseReason: json['pauseReason']?.toString(),
        isOpenNow: json['isOpenNow'] == true,
        canOrderAsap: json['canOrderAsap'] == true,
        canSchedule: json['canSchedule'] == true,
        closedMessage: json['closedMessage']?.toString(),
        pickupEnabled: json['pickup_enabled'] != false,
        deliveryEnabled: json['delivery_enabled'] != false,
        prepTimeMinutes: (json['prep_time_minutes'] as num?)?.toInt() ?? 20,
        maxDeliveryRadiusKm: (json['max_delivery_radius_km'] as num?)?.toDouble() ?? 10,
        minOrderAmount: (json['min_order_amount'] as num?)?.toDouble() ?? 0,
        codEnabled: json['cod_enabled'] != false,
        onlinePaymentEnabled: json['online_payment_enabled'] == true,
        paymentProvider: (json['payment_provider'] ?? 'aba_payway').toString(),
        paymentSandbox: json['payment_sandbox'] != false,
        deliveryFeeTiers: ((json['delivery_fee_tiers'] as List?) ?? [])
            .map((e) => DeliveryFeeTier.fromJson(e as Map<String, dynamic>))
            .toList(),
        scheduledSlots: ((json['scheduledSlots'] as List?) ?? [])
            .map((e) => ScheduledSlot.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class DeliveryFeeTier {
  final double maxKm;
  final double fee;

  DeliveryFeeTier({required this.maxKm, required this.fee});

  factory DeliveryFeeTier.fromJson(Map<String, dynamic> json) => DeliveryFeeTier(
        maxKm: (json['max_km'] as num?)?.toDouble() ?? 0,
        fee: (json['fee'] as num?)?.toDouble() ?? 0,
      );
}

class ScheduledSlot {
  final String date;
  final String time;
  final String label;
  final String iso;

  ScheduledSlot({
    required this.date,
    required this.time,
    required this.label,
    required this.iso,
  });

  factory ScheduledSlot.fromJson(Map<String, dynamic> json) => ScheduledSlot(
        date: (json['date'] ?? '').toString(),
        time: (json['time'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
        iso: (json['iso'] ?? '').toString(),
      );
}

class MenuCategory {
  final int id;
  final String title;

  /// Emoji icon set in POS Settings → Categories (optional).
  final String? icon;

  /// Uploaded category photo path (optional).
  final String? image;

  MenuCategory({required this.id, required this.title, this.icon, this.image});

  factory MenuCategory.fromJson(Map<String, dynamic> json) {
    String? clean(dynamic v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    return MenuCategory(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      icon: clean(json['icon']),
      image: clean(json['image']),
    );
  }
}

class LoyaltyInfo {
  final bool enabled;
  final int pointsBalance;
  final String membershipTier;
  final double dollarValuePerPoint;
  final int minPointsToRedeem;

  LoyaltyInfo({
    required this.enabled,
    required this.pointsBalance,
    required this.membershipTier,
    required this.dollarValuePerPoint,
    required this.minPointsToRedeem,
  });

  factory LoyaltyInfo.fromJson(Map<String, dynamic> json) => LoyaltyInfo(
        enabled: json['enabled'] == true,
        pointsBalance: (json['points_balance'] as num?)?.toInt() ?? 0,
        membershipTier: (json['membership_tier'] ?? 'Standard').toString(),
        dollarValuePerPoint: (json['dollar_value_per_point'] as num?)?.toDouble() ?? 0,
        minPointsToRedeem: (json['min_points_to_redeem'] as num?)?.toInt() ?? 0,
      );

  double get redeemableValue => pointsBalance * dollarValuePerPoint;
}

class MenuItemModel {
  final int id;
  final String title;
  final String description;
  final double price;
  final int? categoryId;
  final String? categoryTitle;
  final String? image;
  final bool isSoldOut;
  final int? stockLimit;
  final List<MenuVariant> variants;
  final List<MenuAddon> addons;

  MenuItemModel({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.categoryId,
    required this.categoryTitle,
    required this.image,
    required this.isSoldOut,
    required this.stockLimit,
    required this.variants,
    required this.addons,
  });

  factory MenuItemModel.fromJson(Map<String, dynamic> json) => MenuItemModel(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: (json['title'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        price: (json['price'] as num?)?.toDouble() ?? 0,
        categoryId: (json['category_id'] as num?)?.toInt(),
        categoryTitle: json['category_title']?.toString(),
        image: json['image']?.toString(),
        isSoldOut: json['is_sold_out'] == true,
        stockLimit: (json['stock_limit'] as num?)?.toInt(),
        variants: ((json['variants'] as List?) ?? [])
            .map((e) => MenuVariant.fromJson(e as Map<String, dynamic>))
            .toList(),
        addons: ((json['addons'] as List?) ?? [])
            .map((e) => MenuAddon.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class MenuVariant {
  final int id;
  final String title;
  final double price;

  MenuVariant({required this.id, required this.title, required this.price});

  factory MenuVariant.fromJson(Map<String, dynamic> json) => MenuVariant(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: (json['title'] ?? '').toString(),
        price: (json['price'] as num?)?.toDouble() ?? 0,
      );
}

class MenuAddon {
  final int id;
  final String title;
  final double price;

  MenuAddon({required this.id, required this.title, required this.price});

  factory MenuAddon.fromJson(Map<String, dynamic> json) => MenuAddon(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: (json['title'] ?? '').toString(),
        price: (json['price'] as num?)?.toDouble() ?? 0,
      );
}
