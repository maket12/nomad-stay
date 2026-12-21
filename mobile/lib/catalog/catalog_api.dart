import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'catalog_models.dart';

class CatalogApi {
  CatalogApi({
    required this._baseUrl,
    required this._client,
    String demoBookingToken = '',
  }) : _demoBookingToken = demoBookingToken.trim();

  final Uri _baseUrl;
  final http.Client _client;
  final String _demoBookingToken;
  final _reservationAttempts =
      <_PropertyStay, Map<String, _ReservationAttempt>>{};

  Future<SearchResult> search(SearchQuery query) async {
    final json = await _read(
      _client.post(
        _baseUrl.resolve('/api/v1/properties/search'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(query.toJson()),
      ),
    );
    return SearchResult.fromJson(json);
  }

  Future<PropertyDetails> details(String propertyId, SearchQuery query) async {
    final url = _baseUrl
        .resolve('/api/v1/properties/${Uri.encodeComponent(propertyId)}')
        .replace(queryParameters: query.stayParameters);
    final json = await _read(_client.get(url));
    return PropertyDetails.fromJson(json);
  }

  Future<Map<String, dynamic>> _read(Future<http.Response> request) async {
    final response = await _send(request);

    switch (response.statusCode) {
      case 200:
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        throw const FormatException('Expected an object from the catalog API');
      case 400:
        throw const CatalogException('Проверьте даты и параметры поиска');
      case 404:
        throw const CatalogException('Объект больше недоступен');
      default:
        throw const CatalogException('Сервер каталога временно недоступен');
    }
  }

  Future<BookingHold> reserveRoom(
    String roomId,
    SearchQuery query,
    String idempotencyKey,
  ) async {
    if (_demoBookingToken.isEmpty) {
      throw const _ReservationRejected('Демобронирование не настроено');
    }
    final response = await _send(
      _client.post(
        _baseUrl.resolve('/api/v1/bookings'),
        headers: {
          'Content-Type': 'application/json; charset=utf-8',
          'Authorization': 'Bearer $_demoBookingToken',
          'Idempotency-Key': idempotencyKey,
        },
        body: jsonEncode({'room_id': roomId, ...query.stayPayload}),
      ),
    );

    switch (response.statusCode) {
      case 200:
      case 201:
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        return BookingHold.fromJson(json as Map<String, dynamic>);
      case 400:
        throw const _ReservationRejected('Проверьте даты и число гостей');
      case 401:
        throw const _ReservationRejected(
          'Сервер отклонил токен демобронирования',
        );
      case 404:
      case 409:
        throw const _ReservationRejected('Номер больше недоступен на эти даты');
      default:
        throw const CatalogException('Сервис бронирования временно недоступен');
    }
  }

  List<RoomOffer> resumableRooms(String propertyId, SearchQuery query) {
    final attempts = _reservationAttempts[_propertyStay(propertyId, query)];
    if (attempts == null) return [];

    final now = DateTime.now();
    return [
      for (final attempt in attempts.values)
        if (attempt.canResume(now)) attempt.room,
    ];
  }

  Future<BookingHold> reserveOffer(
    String propertyId,
    RoomOffer room,
    SearchQuery query, {
    required bool renew,
  }) {
    final attempts = _reservationAttempts.putIfAbsent(
      _propertyStay(propertyId, query),
      () => {},
    );
    if (renew) attempts.remove(room.id);
    final attempt = attempts.putIfAbsent(
      room.id,
      () => _ReservationAttempt(room),
    );
    return attempt.request ??= _reserveAttempt(attempts, attempt, query);
  }

  Future<BookingHold> _reserveAttempt(
    Map<String, _ReservationAttempt> attempts,
    _ReservationAttempt attempt,
    SearchQuery query,
  ) async {
    try {
      final hold = await reserveRoom(attempt.room.id, query, attempt.key);
      attempt.hold = hold;
      return hold;
    } on _ReservationRejected {
      if (identical(attempts[attempt.room.id], attempt)) {
        attempts.remove(attempt.room.id);
      }
      rethrow;
    } finally {
      attempt.request = null;
    }
  }

  Future<http.Response> _send(Future<http.Response> request) async {
    try {
      return await request.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const CatalogException('Сервер долго отвечает. Попробуйте ещё раз');
    } on http.ClientException {
      throw const CatalogException('Нет соединения с сервером');
    }
  }
}

class CatalogException implements Exception {
  const CatalogException(this.message);

  final String message;
}

class _ReservationRejected extends CatalogException {
  const _ReservationRejected(super.message);
}

typedef _PropertyStay = (String, DateTime, DateTime, int);

_PropertyStay _propertyStay(String propertyId, SearchQuery query) =>
    (propertyId, query.checkIn, query.checkOut, query.guests);

class _ReservationAttempt {
  _ReservationAttempt(this.room);

  final RoomOffer room;
  final String key = newBookingKey();
  Future<BookingHold>? request;
  BookingHold? hold;

  bool canResume(DateTime now) {
    final result = hold;
    return result == null ||
        (result.status == BookingStatus.pendingPayment &&
            result.expiresAt.isAfter(now));
  }
}

String newBookingKey() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
