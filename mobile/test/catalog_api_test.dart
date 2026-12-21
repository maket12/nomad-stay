import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nomad_stay/catalog/catalog_api.dart';
import 'package:nomad_stay/catalog/catalog_models.dart';

import 'catalog_fixture.dart';

void main() {
  final query = SearchQuery(
    city: 'Ho Chi Minh City',
    checkIn: DateTime(2027, 1, 15),
    checkOut: DateTime(2027, 1, 25),
    guests: 2,
    maxTotalPrice: 625,
    minWifiMbps: 50,
    hasVerifiedWorkspace: true,
  );

  test('search sends the selected dates and filters to the catalog', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/properties/search');
      expect(jsonDecode(request.body), {
        'city': 'Ho Chi Minh City',
        'check_in': '2027-01-15',
        'check_out': '2027-01-25',
        'guests': 2,
        'filters': {
          'max_total_price': 625,
          'min_wifi_mbps': 50,
          'has_verified_workspace': true,
        },
      });
      return http.Response.bytes(utf8.encode(jsonEncode(studioSearch)), 200);
    });
    addTearDown(client.close);
    final api = CatalogApi(
      baseUrl: Uri.parse('http://127.0.0.1:8080'),
      client: client,
    );

    final result = await api.search(query);
    expect(result.nights, 10);
    expect(result.items.single.pricing.finalTotalPrice, 625);
    expect(result.items.single.property.metrics.wifiDownloadMbps, 115);
  });

  test('details preserve the selected stay and unknown workspace', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/properties/$studioId');
      expect(request.url.queryParameters, {
        'check_in': '2027-01-15',
        'check_out': '2027-01-25',
        'guests': '2',
      });
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            ...studioDetails,
            'nomad_metrics': {
              'wifi_download_mbps': null,
              'last_verified_at': null,
              'wifi_source': null,
              'has_verified_workspace': null,
            },
          }),
        ),
        200,
      );
    });
    addTearDown(client.close);
    final api = CatalogApi(
      baseUrl: Uri.parse('http://localhost'),
      client: client,
    );

    final result = await api.details(studioId, query);
    expect(result.description, 'Студия с рабочим столом и отдельной кухней');
    expect(result.property.metrics.wifiDownloadMbps, isNull);
    expect(result.property.metrics.hasVerifiedWorkspace, isNull);
    expect(result.rooms.single.pricing.refundableDeposit, 50);
  });

  test('a payment conflict reloads the current booking status', () async {
    final requests = <String>[];
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer demo-token');
      requests.add('${request.method} ${request.url.path}');
      if (request.method == 'POST') return http.Response('', 409);
      return http.Response(
        jsonEncode({
          'booking_id': 'booking-1',
          'status': 'expired',
          'hold_expires_at': '2027-01-15T12:00:00Z',
          'pricing': studioPricing,
          'currency': 'USD',
        }),
        200,
      );
    });
    addTearDown(client.close);
    final api = CatalogApi(
      baseUrl: Uri.parse('http://localhost'),
      client: client,
      demoBookingToken: 'demo-token',
    );

    final booking = await api.submitDemoPayment(
      'booking-1',
      DemoPaymentOutcome.success,
    );

    expect(booking.id, 'booking-1');
    expect(booking.status, BookingStatus.expired);
    expect(requests, [
      'POST /api/v1/bookings/booking-1/demo-payment',
      'GET /api/v1/bookings/booking-1',
    ]);
  });

  test('a rejected reservation is not offered for recovery', () async {
    final client = MockClient((_) async => http.Response('', 401));
    addTearDown(client.close);
    final api = CatalogApi(
      baseUrl: Uri.parse('http://localhost'),
      client: client,
      demoBookingToken: 'invalid-token',
    );
    final details = PropertyDetails.fromJson(studioDetails);
    final attempt = api.reservationFor(
      details.property.title,
      details.rooms.single,
      query,
    );

    await expectLater(
      api.reserveAttempt(attempt, renew: false),
      throwsA(isA<CatalogException>()),
    );
    expect(api.activeReservations.value, isEmpty);
  });

  test(
    'an expired response from the old key does not discard the renewed attempt',
    () async {
      final started = Completer<void>();
      final previous = Completer<http.Response>();
      final response = {
        'booking_id': 'booking-1',
        'status': 'expired',
        'hold_expires_at': '2027-01-15T12:00:00Z',
        'pricing': studioPricing,
        'currency': 'USD',
      };
      final keys = <String>[];
      final client = MockClient((request) async {
        keys.add(request.headers['idempotency-key']!);
        if (keys.length == 1) {
          started.complete();
          return previous.future;
        }
        return http.Response(
          jsonEncode({...response, 'status': 'pending_payment'}),
          201,
        );
      });
      addTearDown(client.close);
      final api = CatalogApi(
        baseUrl: Uri.parse('http://localhost'),
        client: client,
        demoBookingToken: 'demo-token',
      );
      final details = PropertyDetails.fromJson(studioDetails);
      final attempt = api.reservationFor(
        details.property.title,
        details.rooms.single,
        query,
      );
      final oldRequest = api.reserveAttempt(attempt, renew: false);
      await started.future;
      final reopenedRequest = api.reserveAttempt(attempt, renew: false);

      await api.reserveAttempt(attempt, renew: true);
      previous.complete(http.Response(jsonEncode(response), 200));
      expect((await oldRequest).status, BookingStatus.expired);
      expect((await reopenedRequest).status, BookingStatus.expired);
      expect(keys, hasLength(2));
      expect(keys.first, isNot(keys.last));
      expect(api.activeReservations.value, [attempt]);
    },
  );
}
