class SearchQuery {
  const SearchQuery({
    required this.city,
    required this.checkIn,
    required this.checkOut,
    required this.guests,
    this.maxTotalPrice,
    this.minWifiMbps,
    this.hasVerifiedWorkspace = false,
  });

  final String city;
  final DateTime checkIn;
  final DateTime checkOut;
  final int guests;
  final double? maxTotalPrice;
  final int? minWifiMbps;
  final bool hasVerifiedWorkspace;

  Map<String, Object> get stayPayload => {
    'check_in': _apiDate(checkIn),
    'check_out': _apiDate(checkOut),
    'guests': guests,
  };

  Map<String, String> get stayParameters =>
      stayPayload.map((key, value) => MapEntry(key, value.toString()));

  Map<String, Object> toJson() {
    final filters = {
      if (maxTotalPrice != null) 'max_total_price': maxTotalPrice,
      if (minWifiMbps != null) 'min_wifi_mbps': minWifiMbps,
      if (hasVerifiedWorkspace) 'has_verified_workspace': true,
    };
    return {
      'city': city,
      ...stayPayload,
      if (filters.isNotEmpty) 'filters': filters,
    };
  }
}

String _apiDate(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

class SearchResult {
  const SearchResult._(this.totalFound, this.nights, this.currency, this.items);

  factory SearchResult.fromJson(Map<String, dynamic> json) {
    final meta = json['meta'] as Map<String, dynamic>;
    final items = (json['items'] as List)
        .map((item) => SearchItem.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
    return SearchResult._(
      meta['total_found'] as int,
      meta['nights'] as int,
      meta['currency'] as String,
      items,
    );
  }

  final int totalFound;
  final int nights;
  final String currency;
  final List<SearchItem> items;
}

class SearchItem {
  SearchItem.fromJson(Map<String, dynamic> json)
    : property = CatalogProperty.fromJson(json),
      pricing = Pricing.fromJson(json['pricing'] as Map<String, dynamic>);

  final CatalogProperty property;
  final Pricing pricing;
}

class CatalogProperty {
  CatalogProperty.fromJson(Map<String, dynamic> json)
    : id = json['property_id'] as String,
      title = json['title'] as String,
      city = json['city'] as String,
      type = json['property_type'] as String,
      isDemo = json['is_demo'] as bool,
      metrics = NomadMetrics.fromJson(
        json['nomad_metrics'] as Map<String, dynamic>,
      );

  final String id;
  final String title;
  final String city;
  final String type;
  final bool isDemo;
  final NomadMetrics metrics;
}

class NomadMetrics {
  NomadMetrics.fromJson(Map<String, dynamic> json)
    : wifiDownloadMbps = json['wifi_download_mbps'] as int?,
      lastVerifiedAt = DateTime.tryParse(
        json['last_verified_at'] as String? ?? '',
      ),
      wifiSource = json['wifi_source'] as String?,
      hasVerifiedWorkspace = json['has_verified_workspace'] as bool?;

  final int? wifiDownloadMbps;
  final DateTime? lastVerifiedAt;
  final String? wifiSource;
  final bool? hasVerifiedWorkspace;
}

class PropertyDetails {
  PropertyDetails.fromJson(Map<String, dynamic> json)
    : property = CatalogProperty.fromJson(json),
      description = json['description'] as String,
      rooms = (json['rooms'] as List)
          .map((room) => RoomOffer.fromJson(room as Map<String, dynamic>))
          .toList(growable: false);

  final CatalogProperty property;
  final String description;
  final List<RoomOffer> rooms;
}

class RoomOffer {
  RoomOffer.fromJson(Map<String, dynamic> json)
    : id = json['room_id'] as String,
      name = json['name'] as String,
      capacity = json['capacity'] as int,
      pricing = Pricing.fromJson(json['pricing'] as Map<String, dynamic>);

  final String id;
  final String name;
  final int capacity;
  final Pricing pricing;
}

class Pricing {
  Pricing.fromJson(Map<String, dynamic> json)
    : pricePerNight = json['price_per_night'] as num,
      taxesAndFeesTotal = json['taxes_and_fees_total'] as num,
      finalTotalPrice = json['final_total_price'] as num,
      payableNow = json['payable_now'] as num,
      payableAtProperty = json['payable_at_property'] as num,
      refundableDeposit = json['refundable_deposit'] as num;

  final num pricePerNight;
  final num taxesAndFeesTotal;
  final num finalTotalPrice;
  final num payableNow;
  final num payableAtProperty;
  final num refundableDeposit;
}

enum BookingStatus { pendingPayment, confirmed, paymentFailed, expired }

enum DemoPaymentOutcome { success, failure }

class AuthSession {
  AuthSession({
    required this.email,
    required this.accessToken,
    required this.tokenType,
    required this.expiresIn,
    DateTime? issuedAt,
  }) : expiresAt = (issuedAt ?? DateTime.now()).add(
         Duration(seconds: expiresIn),
       );

  factory AuthSession.fromJson(Map<String, dynamic> json, String email) {
    return AuthSession(
      email: email.trim(),
      accessToken: json['access_token'] as String,
      tokenType: (json['token_type'] as String?) ?? 'Bearer',
      expiresIn: json['expires_in'] as int,
    );
  }

  final String email;
  final String accessToken;
  final String tokenType;
  final int expiresIn;
  final DateTime expiresAt;

  bool get isExpired => !expiresAt.isAfter(DateTime.now());
}

class BookingHold {
  BookingHold.fromJson(Map<String, dynamic> json)
    : id = json['booking_id'] as String,
      status = _bookingStatusFromJson(json['status']),
      expiresAt = DateTime.parse(json['hold_expires_at'] as String),
      currency = json['currency'] as String,
      pricing = Pricing.fromJson(json['pricing'] as Map<String, dynamic>);

  final String id;
  final BookingStatus status;
  final DateTime expiresAt;
  final String currency;
  final Pricing pricing;
}

class BookingSummary {
  BookingSummary.fromJson(Map<String, dynamic> json)
    : id = json['booking_id'] as String,
      roomId = json['room_id'] as String,
      checkIn = DateTime.parse(json['check_in'] as String),
      checkOut = DateTime.parse(json['check_out'] as String),
      guests = json['guests'] as int,
      status = _bookingStatusFromJson(json['status']),
      expiresAt = DateTime.parse(json['hold_expires_at'] as String),
      currency = json['currency'] as String,
      pricing = Pricing.fromJson(json['pricing'] as Map<String, dynamic>);

  final String id;
  final String roomId;
  final DateTime checkIn;
  final DateTime checkOut;
  final int guests;
  final BookingStatus status;
  final DateTime expiresAt;
  final String currency;
  final Pricing pricing;
}

BookingStatus _bookingStatusFromJson(Object? value) => switch (value) {
  'pending_payment' => BookingStatus.pendingPayment,
  'confirmed' => BookingStatus.confirmed,
  'payment_failed' => BookingStatus.paymentFailed,
  'expired' => BookingStatus.expired,
  _ => throw const FormatException('Unknown booking status'),
};
