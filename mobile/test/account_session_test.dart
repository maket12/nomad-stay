import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nomad_stay/catalog/catalog_api.dart';
import 'package:nomad_stay/catalog/catalog_models.dart';

import 'catalog_fixture.dart';

void main() {
  test('logging out hides the prior account reservation state', () async {
    final client = MockClient((request) async {
      final login = request.url.path.endsWith('/login');
      return http.Response(
        jsonEncode(
          login
              ? {'access_token': 'fixture-account', 'expires_in': 3600}
              : {
                  'booking_id': 'test-booking',
                  'status': 'pending_payment',
                  'hold_expires_at': '2027-01-15T12:00:00Z',
                  'pricing': studioPricing,
                  'currency': 'USD',
                },
        ),
        login ? 200 : 201,
      );
    });
    addTearDown(client.close);
    final api = CatalogApi(
      baseUrl: Uri.parse('http://localhost'),
      client: client,
    );
    final details = PropertyDetails.fromJson(studioDetails);
    final query = SearchQuery(
      city: 'Ho Chi Minh City',
      checkIn: DateTime(2027, 1, 15),
      checkOut: DateTime(2027, 1, 25),
      guests: 2,
    );
    await api.login(email: 'a@example.test', password: 'fixture-password');
    final attempt = api.reservationFor(
      details.property.title,
      details.rooms.single,
      query,
    );
    await api.reserveAttempt(attempt, renew: false);
    expect(api.activeReservations.value, hasLength(1));

    api.logout();
    expect(api.activeReservations.value, isEmpty);
  });

  test(
    'a late rejection from the old account leaves the new session active',
    () async {
      final requestSent = Completer<void>();
      final previous = Completer<http.Response>();
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/login')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'access_token': body['email'], 'expires_in': 3600}),
            200,
          );
        }
        requestSent.complete();
        return previous.future;
      });
      addTearDown(client.close);
      final api = CatalogApi(
        baseUrl: Uri.parse('http://localhost'),
        client: client,
      );
      final details = PropertyDetails.fromJson(studioDetails);
      final query = SearchQuery(
        city: 'Ho Chi Minh City',
        checkIn: DateTime(2027, 1, 15),
        checkOut: DateTime(2027, 1, 25),
        guests: 2,
      );
      await api.login(email: 'a@example.test', password: 'fixture-password');
      final attempt = api.reservationFor(
        details.property.title,
        details.rooms.single,
        query,
      );
      final denied = expectLater(
        api.reserveAttempt(attempt, renew: false),
        throwsA(isA<SessionExpiredException>()),
      );
      await requestSent.future;
      api.logout();
      await api.login(email: 'b@example.test', password: 'fixture-password');
      previous.complete(http.Response('', 401));
      await denied;

      expect(api.session.value?.email, 'b@example.test');
      expect(api.activeReservations.value, isEmpty);
      expect(api.canAccessReservation(attempt), isFalse);
      await expectLater(
        api.reserveAttempt(attempt, renew: false),
        throwsA(isA<SessionExpiredException>()),
      );
    },
  );

  test(
    'the original account can resume a reserve after signing in again',
    () async {
      final keys = <String>[];
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/login')) {
          return http.Response(
            jsonEncode({'access_token': 'fixture-account', 'expires_in': 3600}),
            200,
          );
        }
        keys.add(request.headers['idempotency-key']!);
        if (keys.length == 1) return http.Response('', 401);
        return http.Response(
          jsonEncode({
            'booking_id': 'same-booking',
            'status': 'pending_payment',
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
      );
      final details = PropertyDetails.fromJson(studioDetails);
      final query = SearchQuery(
        city: 'Ho Chi Minh City',
        checkIn: DateTime(2027, 1, 15),
        checkOut: DateTime(2027, 1, 25),
        guests: 2,
      );
      final attempt = api.reservationFor(
        details.property.title,
        details.rooms.single,
        query,
      );
      await expectLater(
        api.reserveAttempt(attempt, renew: false),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(keys, isEmpty);
      await api.login(email: 'a@example.test', password: 'fixture-password');
      await expectLater(
        api.reserveAttempt(attempt, renew: false),
        throwsA(isA<SessionExpiredException>()),
      );
      await api.login(email: 'A@example.test', password: 'fixture-password');
      final restored = api.reservationFor(
        details.property.title,
        details.rooms.single,
        query,
      );
      expect(identical(restored, attempt), isTrue);
      final hold = await api.reserveAttempt(restored, renew: false);
      expect(hold.id, 'same-booking');
      expect(keys, hasLength(2));
      expect(keys.first, keys.last);
    },
  );

  test('a cancelled login does not activate a session', () async {
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({'access_token': 'fixture-account', 'expires_in': 3600}),
        200,
      ),
    );
    addTearDown(client.close);
    final api = CatalogApi(
      baseUrl: Uri.parse('http://localhost'),
      client: client,
    );
    await api.login(
      email: 'a@example.test',
      password: 'fixture-password',
      canComplete: () => false,
    );
    expect(api.session.value, isNull);
  });
}
