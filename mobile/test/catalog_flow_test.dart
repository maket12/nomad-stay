import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomad_stay/app.dart';
import 'package:nomad_stay/catalog/catalog_api.dart';

import 'catalog_fixture.dart';

void main() {
  testWidgets('a user opens the selected property and sees the room price', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.method == 'POST') {
        return reply(studioSearch);
      }
      expect(request.url.path, '/api/v1/properties/$studioId');
      return reply(studioDetails);
    });
    await openApp(tester, client);
    await findHousing(tester);

    expect(find.text('Saigon Work Studio'), findsOneWidget);
    expect(find.text('625 USD'), findsOneWidget);
    await tester.tap(find.text('Saigon Work Studio'));
    await tester.pumpAndSettle();

    expect(find.text('115 Мбит/с'), findsOneWidget);
    expect(find.text('Демонстрационный замер'), findsOneWidget);
    expect(find.text('625 USD'), findsOneWidget);
    expect(find.text('Возвратный депозит'), findsOneWidget);
  });

  testWidgets('a failed search can be retried and shows an empty result', (
    tester,
  ) async {
    var attempts = 0;
    final client = MockClient((_) async {
      attempts++;
      if (attempts == 1) {
        return http.Response('', 503);
      }
      return reply({
        'meta': {'total_found': 0, 'nights': 10, 'currency': 'USD'},
        'items': [],
      });
    });
    await openApp(tester, client);
    await findHousing(tester);

    expect(find.text('Не удалось загрузить варианты'), findsOneWidget);
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Подходящих вариантов нет'), findsOneWidget);
    expect(attempts, 2);
  });

  testWidgets(
    'room reservation retries the same request and shows server pricing',
    (tester) async {
      final bookingKeys = <String>[];
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/properties/search':
            return reply(studioSearch);
          case '/api/v1/properties/$studioId':
            return reply(studioDetails);
          case '/api/v1/bookings':
            expect(request.method, 'POST');
            expect(request.headers['authorization'], 'Bearer demo-token');
            expect(jsonDecode(request.body), {
              'room_id': 'room-1',
              'check_in': '2027-01-15',
              'check_out': '2027-01-25',
              'guests': 2,
            });
            bookingKeys.add(request.headers['idempotency-key']!);
            if (bookingKeys.length == 1) return http.Response('', 503);
            final expired = bookingKeys.length == 2;
            return reply({
              'booking_id': 'booking-1',
              'status': expired ? 'expired' : 'pending_payment',
              'hold_expires_at': DateTime.now()
                  .toUtc()
                  .add(Duration(minutes: expired ? -1 : 5))
                  .toIso8601String(),
              'currency': 'EUR',
              'pricing': {...studioPricing, 'final_total_price': 642},
            }, status: expired ? 200 : 201);
          default:
            fail('Unexpected request: ${request.url}');
        }
      });

      await openApp(tester, client, demoBookingToken: 'demo-token');
      await findHousing(tester);
      await tester.tap(find.text('Saigon Work Studio'));
      await tester.pumpAndSettle();
      final reserveButton = find.widgetWithText(
        FilledButton,
        'Зарезервировать',
      );
      await tester.ensureVisible(reserveButton);
      await tester.tap(reserveButton);
      await tester.pumpAndSettle();

      expect(find.text('Не удалось зарезервировать номер'), findsOneWidget);
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();

      expect(bookingKeys, hasLength(2));
      expect(bookingKeys.first, bookingKeys.last);
      expect(
        bookingKeys.first,
        matches(RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')),
      );
      expect(find.text('Срок резерва истёк'), findsOneWidget);
      expect(find.textContaining('До конца резерва'), findsNothing);
      await tester.tap(find.text('Зарезервировать снова'));
      await tester.tap(find.text('Зарезервировать снова'));
      await tester.pumpAndSettle();

      expect(bookingKeys, hasLength(3));
      expect(bookingKeys.last, isNot(bookingKeys.first));
      expect(find.text('642 EUR'), findsOneWidget);
      expect(find.text('Подтверждённая сумма за весь срок'), findsOneWidget);
      expect(find.textContaining('До конца резерва'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('О жилье'), findsOneWidget);
    },
  );

  testWidgets(
    'a lost reservation response can be recovered after reopening the property',
    (tester) async {
      final bookingKeys = <String>[];
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/properties/search':
            return reply(studioSearch);
          case '/api/v1/properties/$studioId':
            return reply(
              bookingKeys.isEmpty
                  ? studioDetails
                  : {...studioDetails, 'rooms': []},
            );
          case '/api/v1/bookings':
            bookingKeys.add(request.headers['idempotency-key']!);
            if (bookingKeys.length == 1) {
              throw http.ClientException('Lost reservation response');
            }
            if (bookingKeys.last != bookingKeys.first) {
              return http.Response('', 409);
            }
            return reply({
              'booking_id': 'booking-1',
              'status': 'pending_payment',
              'hold_expires_at': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 5))
                  .toIso8601String(),
              'currency': 'EUR',
              'pricing': {...studioPricing, 'final_total_price': 642},
            });
          default:
            fail('Unexpected request: ${request.url}');
        }
      });

      await openApp(tester, client, demoBookingToken: 'demo-token');
      await findHousing(tester);
      await tester.tap(find.text('Saigon Work Studio'));
      await tester.pumpAndSettle();
      final reserve = find.widgetWithText(FilledButton, 'Зарезервировать');
      await tester.ensureVisible(reserve);
      await tester.tap(reserve);
      await tester.pumpAndSettle();
      expect(find.text('Не удалось зарезервировать номер'), findsOneWidget);

      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Saigon Work Studio'));
      await tester.pumpAndSettle();
      expect(reserve, findsNothing);
      final resume = find.text('Продолжить бронирование');
      await tester.ensureVisible(resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();

      expect(bookingKeys, hasLength(2));
      expect(bookingKeys.last, bookingKeys.first);
      expect(find.text('Номер зарезервирован'), findsOneWidget);
      expect(find.text('642 EUR'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    },
  );
}

http.Response reply(Object data, {int status = 200}) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), status);

Future<void> openApp(
  WidgetTester tester,
  http.Client client, {
  String demoBookingToken = '',
}) async {
  addTearDown(client.close);
  await tester.pumpWidget(
    NomadStayApp(
      api: CatalogApi(
        baseUrl: Uri.parse('http://localhost'),
        client: client,
        demoBookingToken: demoBookingToken,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> findHousing(WidgetTester tester) async {
  final button = find.widgetWithText(FilledButton, 'Найти жильё');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}
