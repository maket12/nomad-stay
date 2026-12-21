import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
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
  final _activeReservations = ValueNotifier<List<ReservationAttempt>>([]);
  final _session = ValueNotifier<AuthSession?>(null);

  ValueListenable<List<ReservationAttempt>> get activeReservations =>
      _activeReservations;

  ValueListenable<AuthSession?> get session => _session;

  bool get isSignedIn => _session.value != null && !_session.value!.isExpired;

  String get _activeToken => _session.value?.accessToken ?? _demoBookingToken;

  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim();
    final response = await _send(
      _client.post(
        _baseUrl.resolve('/api/v1/auth/login'),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'email': trimmedEmail, 'password': password}),
      ),
    );

    switch (response.statusCode) {
      case 200:
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          final auth = AuthSession.fromJson(decoded, trimmedEmail);
          _session.value = auth;
          return auth;
        }
        throw const FormatException('Expected an object from the auth API');
      case 400:
        throw const CatalogException('Укажите корректный email и пароль');
      case 401:
        throw const CatalogException('Неверный email или пароль');
      default:
        throw const CatalogException('Сервис входа временно недоступен');
    }
  }

  void logout() {
    _session.value = null;
  }

  ReservationAttempt reservationFor(
    String propertyTitle,
    RoomOffer room,
    SearchQuery query,
  ) {
    for (final attempt in _activeReservations.value) {
      final stay = attempt.query;
      if (attempt.room.id == room.id &&
          stay.checkIn == query.checkIn &&
          stay.checkOut == query.checkOut &&
          stay.guests == query.guests) {
        return attempt;
      }
    }
    return ReservationAttempt._(propertyTitle, room, query);
  }

  Future<BookingHold> reserveAttempt(
    ReservationAttempt attempt, {
    required bool renew,
  }) async {
    if (_session.value != null && _session.value!.isExpired) {
      _session.value = null;
      throw const SessionExpiredException();
    }
    if (_activeToken.isEmpty) {
      throw const CatalogException('Войдите в аккаунт для бронирования');
    }
    final inFlight = attempt._request;
    if (!renew && inFlight != null) return inFlight;

    final alreadyActive = _activeReservations.value.contains(attempt);
    if (renew) attempt._key = newBookingKey();
    final key = attempt._key;
    if (!alreadyActive) {
      _activeReservations.value = [..._activeReservations.value, attempt];
    }

    final request = _requestReservation(
      attempt,
      key,
      forgetIfRejected: !alreadyActive || renew,
    );
    attempt._request = request;
    return request;
  }

  Future<BookingHold> _requestReservation(
    ReservationAttempt attempt,
    String key, {
    required bool forgetIfRejected,
  }) async {
    try {
      final hold = await reserveRoom(attempt.room.id, attempt.query, key);
      _applyReservationStatus(attempt, key, hold.status);
      return hold;
    } on RoomUnavailableException {
      _finishReservation(attempt, key);
      rethrow;
    } on _BookingRejectedException {
      if (forgetIfRejected) _finishReservation(attempt, key);
      rethrow;
    } finally {
      if (attempt._key == key) attempt._request = null;
    }
  }

  Future<BookingHold> payForAttempt(
    ReservationAttempt attempt,
    String bookingId,
    DemoPaymentOutcome outcome,
  ) async {
    final key = attempt._key;
    final result = await submitDemoPayment(bookingId, outcome);
    _applyReservationStatus(attempt, key, result.status);
    return result;
  }

  void _applyReservationStatus(
    ReservationAttempt attempt,
    String key,
    BookingStatus status,
  ) {
    if (attempt._key != key) return;
    if (status == BookingStatus.confirmed && !attempt.isConfirmed) {
      attempt._isConfirmed = true;
      _activeReservations.value = [..._activeReservations.value];
    } else if (status == BookingStatus.expired ||
        status == BookingStatus.paymentFailed) {
      _finishReservation(attempt, key);
    }
  }

  void _finishReservation(ReservationAttempt attempt, String key) {
    if (attempt._key != key) return;
    _activeReservations.value = [
      for (final active in _activeReservations.value)
        if (!identical(active, attempt)) active,
    ];
  }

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
    final response = await _send(
      _client.post(
        _baseUrl.resolve('/api/v1/bookings'),
        headers: {..._bookingHeaders, 'Idempotency-Key': idempotencyKey},
        body: jsonEncode({'room_id': roomId, ...query.stayPayload}),
      ),
    );

    switch (response.statusCode) {
      case 200:
      case 201:
        return _decodeBooking(response);
      case 400:
        throw const _BookingRejectedException('Проверьте даты и число гостей');
      case 401:
        if (_session.value != null) {
          _session.value = null;
          throw const SessionExpiredException();
        }
        throw const _BookingRejectedException(
          'Сервер отклонил токен демобронирования',
        );
      case 404:
      case 409:
        throw const RoomUnavailableException();
      default:
        throw const CatalogException('Сервис бронирования временно недоступен');
    }
  }

  Future<BookingHold> submitDemoPayment(
    String bookingId,
    DemoPaymentOutcome outcome,
  ) async {
    final bookingPath = '/api/v1/bookings/${Uri.encodeComponent(bookingId)}';
    final response = await _send(
      _client.post(
        _baseUrl.resolve('$bookingPath/demo-payment'),
        headers: _bookingHeaders,
        body: jsonEncode({'outcome': outcome.name}),
      ),
    );

    switch (response.statusCode) {
      case 200:
        return _decodeBooking(response);
      case 401:
        if (_session.value != null) {
          _session.value = null;
          throw const SessionExpiredException();
        }
        throw const CatalogException('Сервер отклонил токен демобронирования');
      case 404:
        throw const CatalogException('Бронь не найдена');
      case 409:
        final current = await _send(
          _client.get(_baseUrl.resolve(bookingPath), headers: _bookingHeaders),
        );
        if (current.statusCode == 200) {
          final booking = _decodeBooking(current);
          if (booking.status != BookingStatus.pendingPayment) return booking;
        }
        throw const CatalogException('Бронь больше не принимает оплату');
      default:
        throw const CatalogException('Не удалось отправить результат оплаты');
    }
  }

  Future<List<BookingSummary>> myBookings() async {
    final response = await _send(
      _client.get(
        _baseUrl.resolve('/api/v1/me/bookings'),
        headers: _bookingHeaders,
      ),
    );

    switch (response.statusCode) {
      case 200:
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic> && decoded['items'] is List) {
          return (decoded['items'] as List)
              .map(
                (item) => BookingSummary.fromJson(item as Map<String, dynamic>),
              )
              .toList(growable: false);
        }
        throw const FormatException('Expected a booking list from the API');
      case 401:
        if (_session.value != null) {
          _session.value = null;
          throw const SessionExpiredException();
        }
        throw const CatalogException('Требуется вход в аккаунт');
      default:
        throw const CatalogException('Не удалось загрузить список броней');
    }
  }

  Map<String, String> get _bookingHeaders {
    if (_session.value != null && _session.value!.isExpired) {
      _session.value = null;
      throw const SessionExpiredException();
    }
    final token = _activeToken;
    if (token.isEmpty) {
      throw const CatalogException('Войдите в аккаунт для бронирования');
    }
    return {
      'Content-Type': 'application/json; charset=utf-8',
      'Authorization': 'Bearer $token',
    };
  }

  BookingHold _decodeBooking(http.Response response) {
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    return BookingHold.fromJson(json as Map<String, dynamic>);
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

class ReservationAttempt {
  ReservationAttempt._(this.propertyTitle, this.room, this.query);

  final String propertyTitle;
  final RoomOffer room;
  final SearchQuery query;
  String _key = newBookingKey();
  Future<BookingHold>? _request;
  bool _isConfirmed = false;

  bool get isConfirmed => _isConfirmed;
}

class CatalogException implements Exception {
  const CatalogException(this.message);

  final String message;
}

class SessionExpiredException extends CatalogException {
  const SessionExpiredException()
    : super('Сессия истекла. Войдите снова');
}

class _BookingRejectedException extends CatalogException {
  const _BookingRejectedException(super.message);
}

class RoomUnavailableException extends CatalogException {
  const RoomUnavailableException()
    : super('Номер больше недоступен на эти даты');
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
