import '../l10n/l10n.dart';

class StoreInitResponse {
  final StoreInfo store;
  final OrderingConfig ordering;
  final List<MenuCategory> categories;
  final List<MenuItemModel> menuItems;
  final String imageBaseUrl;

  /// Best sellers of the last 30 days, most ordered first.
  final List<int> popularItemIds;

  /// Discounts the server gives by itself, without a code.
  final List<Offer> offers;

  /// Promotion pictures the restaurant uploaded, in the order to show them.
  final List<PromoBanner> banners;

  final String _apiBaseUrl;

  StoreInitResponse({
    required this.store,
    required this.ordering,
    required this.categories,
    required this.menuItems,
    required this.imageBaseUrl,
    this.popularItemIds = const [],
    this.offers = const [],
    this.banners = const [],
    String apiBaseUrl = '',
  }) : _apiBaseUrl = apiBaseUrl;

  factory StoreInitResponse.fromJson(Map<String, dynamic> json, String apiBaseUrl) {
    final storage = json['imageStorage'] as Map<String, dynamic>?;
    final api = apiBaseUrl.replaceAll(RegExp(r'/$'), '');
    final publicUrl = storage?['mode'] == 'cloud' && storage?['publicUrl'] != null
        ? storage!['publicUrl'].toString().replaceAll(RegExp(r'/$'), '')
        : '$api/public';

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
      popularItemIds: ((json['popularItemIds'] as List?) ?? []).map((e) => (e as num).toInt()).toList(),
      offers: ((json['offers'] as List?) ?? []).map((e) => Offer.fromJson(e as Map<String, dynamic>)).toList(),
      banners:
          ((json['banners'] as List?) ?? []).map((e) => PromoBanner.fromJson(e as Map<String, dynamic>)).toList(),
      apiBaseUrl: api,
    );
  }

  String? resolveImageUrl(String? rawPath) {
    if (rawPath == null || rawPath.trim().isEmpty) return null;
    if (rawPath.startsWith('http://') || rawPath.startsWith('https://')) return rawPath;
    // Pictures kept on the server itself are stored with their full path.
    if (rawPath.startsWith('/public/')) return '$_apiBaseUrl$rawPath';
    final clean = rawPath.startsWith('/') ? rawPath.substring(1) : rawPath;
    return '$imageBaseUrl/$clean';
  }
}

class Offer {
  final String title;
  final String description;

  Offer.fromJson(Map<String, dynamic> json)
      : title = (json['title'] ?? '').toString(),
        description = (json['description'] ?? '').toString();
}

class PromoBanner {
  final String image;
  final String title;

  /// What a tap opens: "none", "menu", "category" or "item".
  final String linkType;
  final int? linkId;

  PromoBanner.fromJson(Map<String, dynamic> json)
      : image = (json['image'] ?? '').toString(),
        title = (json['title'] ?? '').toString(),
        linkType = (json['link_type'] ?? 'none').toString(),
        linkId = (json['link_id'] as num?)?.toInt();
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
        brandPrimaryColor: (json['brand_primary_color'] ?? '').toString(),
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
  final Map<String, dynamic> operatingHours;

  String? get hoursToday => hoursTodayFrom(operatingHours);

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
    this.operatingHours = const {},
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
        operatingHours: (json['operating_hours'] as Map?)?.cast<String, dynamic>() ?? const {},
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
  final String _title;
  final Map<String, dynamic>? translations;

  String get title => localized(translations, 'title', _title);

  /// Emoji icon set in POS Settings → Categories (optional).
  final String? icon;

  /// Uploaded category photo path (optional).
  final String? image;

  MenuCategory({required this.id, required String title, this.icon, this.image, this.translations}) : _title = title;

  factory MenuCategory.fromJson(Map<String, dynamic> json) {
    String? clean(dynamic v) {
      final s = v?.toString().trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    return MenuCategory(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      translations: json['translations'] as Map<String, dynamic>?,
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
  final double pointsPerDollar;
  final List<PointsChange> history;

  LoyaltyInfo({
    required this.enabled,
    required this.pointsBalance,
    required this.membershipTier,
    required this.dollarValuePerPoint,
    required this.minPointsToRedeem,
    required this.pointsPerDollar,
    required this.history,
  });

  factory LoyaltyInfo.fromJson(Map<String, dynamic> json) => LoyaltyInfo(
        enabled: json['enabled'] == true,
        pointsBalance: (json['points_balance'] as num?)?.toInt() ?? 0,
        membershipTier: (json['membership_tier'] ?? 'Standard').toString(),
        dollarValuePerPoint: (json['dollar_value_per_point'] as num?)?.toDouble() ?? 0,
        minPointsToRedeem: (json['min_points_to_redeem'] as num?)?.toInt() ?? 0,
        pointsPerDollar: (json['points_per_dollar_spent'] as num?)?.toDouble() ?? 0,
        history: ((json['history'] as List?) ?? [])
            .map((e) => PointsChange.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  double get redeemableValue => pointsBalance * dollarValuePerPoint;
}

/// One line of the points history.
class PointsChange {
  final String type; // EARNED | REDEEMED | VOID_REVERSAL | MANUAL_ADJUSTMENT
  final int points;
  final DateTime? createdAt;

  PointsChange.fromJson(Map<String, dynamic> json)
      : type = (json['type'] ?? '').toString(),
        points = (json['points'] as num?)?.toInt() ?? 0,
        createdAt = DateTime.tryParse((json['created_at'] ?? '').toString());
}

class MenuItemModel {
  final int id;
  final String _title;
  final String _description;
  final Map<String, dynamic>? translations;
  final double price;
  final int? categoryId;
  final String? categoryTitle;
  final String? image;
  final bool isSoldOut;
  final int? stockLimit;
  final List<MenuVariant> variants;
  final List<MenuAddon> addons;

  /// Filled for a set menu: what the customer picks from.
  final List<ComboGroup> comboGroups;

  /// Food labels, e.g. peanuts, halal, spicy.
  final List<String> dietaryTags;

  String get title => localized(translations, 'title', _title);
  String get description => localized(translations, 'description', _description);

  /// The customer has something to choose before adding it.
  bool get hasOptions => variants.isNotEmpty || addons.isNotEmpty || comboGroups.isNotEmpty;

  double get fromPrice =>
      variants.isEmpty ? price : variants.map((v) => v.price).reduce((a, b) => a < b ? a : b);

  /// Matches in any language, so an English search works in the Khmer menu too.
  bool matches(String query) {
    final names = [
      _title,
      _description,
      for (final t in (translations ?? const {}).values)
        if (t is Map) ...t.values,
    ];
    return names.any((n) => n.toString().toLowerCase().contains(query));
  }

  MenuItemModel({
    required this.id,
    required String title,
    required String description,
    this.translations,
    required this.price,
    required this.categoryId,
    required this.categoryTitle,
    required this.image,
    required this.isSoldOut,
    required this.stockLimit,
    required this.variants,
    required this.addons,
    this.comboGroups = const [],
    this.dietaryTags = const [],
  })  : _title = title,
        _description = description;

  factory MenuItemModel.fromJson(Map<String, dynamic> json) => MenuItemModel(
        id: (json['id'] as num?)?.toInt() ?? 0,
        title: (json['title'] ?? '').toString(),
        description: (json['description'] ?? '').toString(),
        translations: json['translations'] as Map<String, dynamic>?,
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
        comboGroups: ((json['combo_groups'] as List?) ?? [])
            .map((e) => ComboGroup.fromJson(e as Map<String, dynamic>))
            .toList(),
        dietaryTags: ((json['dietary_tags'] as List?) ?? []).map((e) => e.toString()).toList(),
      );
}

/// One choice in a set menu, e.g. "Main": pick between [min] and [max].
class ComboGroup {
  final String title;
  final int min;
  final int max;
  final List<ComboOption> options;

  ComboGroup.fromJson(Map<String, dynamic> json)
      : title = (json['title'] ?? '').toString(),
        min = (json['min_select'] as num?)?.toInt() ?? 1,
        max = (json['max_select'] as num?)?.toInt() ?? 1,
        options = ((json['options'] as List?) ?? [])
            .map((e) => ComboOption.fromJson(e as Map<String, dynamic>))
            .toList();

  /// Whether these picks (from any group) are enough for this one.
  bool isComplete(Iterable<int> picked) {
    final count = options.where((o) => picked.contains(o.id)).length;
    return count >= min && count <= max;
  }
}

class ComboOption {
  final int id;
  final String _title;
  final String? variantTitle;
  final Map<String, dynamic>? translations;
  final double extraPrice;
  final bool isSoldOut;

  String get title {
    final name = localized(translations, 'title', _title);
    return variantTitle == null ? name : '$name ($variantTitle)';
  }

  ComboOption.fromJson(Map<String, dynamic> json)
      : id = (json['id'] as num?)?.toInt() ?? 0,
        _title = (json['title'] ?? '').toString(),
        variantTitle = json['variant_title']?.toString(),
        translations = json['translations'] as Map<String, dynamic>?,
        extraPrice = (json['extra_price'] as num?)?.toDouble() ?? 0,
        isSoldOut = json['is_sold_out'] == true;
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

/// One location of the business, as listed on the branch picker.
class Branch {
  final String storeCode;
  final String name;
  final String address;
  final String phone;
  final String? image;
  final double? lat;
  final double? lng;
  final bool isOpenNow;
  final bool isPaused;
  final bool canSchedule;
  final bool pickupEnabled;
  final bool deliveryEnabled;
  final int prepTimeMinutes;
  final Map<String, dynamic> operatingHours;

  Branch.fromJson(Map<String, dynamic> json)
      : storeCode = (json['store_code'] ?? '').toString(),
        name = (json['name'] ?? '').toString(),
        address = (json['address'] ?? '').toString(),
        phone = (json['phone'] ?? '').toString(),
        image = json['image']?.toString(),
        lat = (json['store_lat'] as num?)?.toDouble(),
        lng = (json['store_lng'] as num?)?.toDouble(),
        isOpenNow = json['isOpenNow'] == true,
        isPaused = json['isPaused'] == true,
        canSchedule = json['canSchedule'] == true,
        pickupEnabled = json['pickup_enabled'] != false,
        deliveryEnabled = json['delivery_enabled'] != false,
        prepTimeMinutes = (json['prep_time_minutes'] as num?)?.toInt() ?? 20,
        operatingHours = (json['operating_hours'] as Map?)?.cast<String, dynamic>() ?? const {};

  /// Today's hours in Cambodia, e.g. "08:00 – 22:00"; null when closed all day.
  String? get hoursToday => hoursTodayFrom(operatingHours);
}

String? hoursTodayFrom(Map<String, dynamic> hours) {
  const days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
  final today = hours[days[cambodiaTime(DateTime.now()).weekday - 1]];
  if (today is! Map || today['enabled'] != true) return null;
  return '${today['open']} – ${today['close']}';
}

/// Stores run on Cambodia time (UTC+7) wherever the phone is.
DateTime cambodiaTime(DateTime t) => t.toUtc().add(const Duration(hours: 7));
