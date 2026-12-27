import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nomad_stay/app.dart';
import 'package:nomad_stay/catalog/catalog_api.dart';

import 'catalog_fixture.dart';

void main() {
  testWidgets('search labels fit on a narrow screen without overscroll', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await openApp(tester, MockClient((_) async => reply(studioSearch)));

    expect(find.text('Демоверсия'), findsNothing);
    final budgetLabel = find.text('Бюджет, USD');
    final budgetField = find.byType(TextFormField).at(2);
    expect(
      tester.getBottomLeft(budgetLabel).dy,
      lessThanOrEqualTo(tester.getTopLeft(budgetField).dy),
    );

    final city = find.text('Город');
    final originalPosition = tester.getTopLeft(city);
    final gesture = await tester.startGesture(tester.getCenter(city));
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump();
    expect(tester.getTopLeft(city), originalPosition);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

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
            expectSync(request.method, 'POST');
            expectSync(request.headers['authorization'], 'Bearer demo-token');
            expectSync(jsonDecode(request.body), {
              'room_id': 'room-1',
              'check_in': '2027-01-15',
              'check_out': '2027-01-25',
              'guests': 2,
            });
            bookingKeys.add(request.headers['idempotency-key']!);
            if (bookingKeys.length == 1) return http.Response('', 503);
            final expired = bookingKeys.length == 2;
            return reply({
              'booking_id': expired ? 'expired-booking' : 'new-booking',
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
      expect(find.text('expired-booking'), findsOneWidget);
      expect(find.textContaining('До конца резерва'), findsNothing);
      final renew = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Зарезервировать снова'),
      );
      renew.onPressed!();
      renew.onPressed!();
      await tester.pumpAndSettle();

      expect(bookingKeys, hasLength(3));
      expect(bookingKeys.last, isNot(bookingKeys.first));
      expect(find.text('new-booking'), findsOneWidget);
      expect(find.text('642 EUR'), findsOneWidget);
      expect(find.text('За весь срок'), findsOneWidget);
      expect(find.textContaining('До конца резерва'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('О жилье'), findsOneWidget);
    },
  );
  testWidgets(
    'a lost reservation response can be recovered after leaving the property',
    (tester) async {
      final keys = <String>[];
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/properties/search':
            return reply(
              keys.isEmpty
                  ? studioSearch
                  : {
                      'meta': {
                        'total_found': 0,
                        'nights': 10,
                        'currency': 'USD',
                      },
                      'items': [],
                    },
            );
          case '/api/v1/properties/$studioId':
            return reply(
              keys.isEmpty ? studioDetails : {...studioDetails, 'rooms': []},
            );
          case '/api/v1/bookings':
            keys.add(request.headers['idempotency-key']!);
            if (keys.length == 1) throw http.ClientException('response lost');
            return reply({
              'booking_id': 'original-booking',
              'status': 'pending_payment',
              'hold_expires_at': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 5))
                  .toIso8601String(),
              'currency': 'USD',
              'pricing': studioPricing,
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
      expect(find.text('Нет соединения с сервером'), findsOneWidget);

      for (var i = 0; i < 3; i++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await findHousing(tester);
      expect(find.text('Подходящих вариантов нет'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final resume = find.text('Продолжить бронирование');
      expect(resume, findsOneWidget);
      await tester.ensureVisible(resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();

      expect(find.text('original-booking'), findsOneWidget);
      expect(keys, hasLength(2));
      expect(keys.first, keys.last);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    },
  );

  for (final (label, outcome, status, message) in [
    ('Имитировать оплату', 'success', 'confirmed', 'Бронь подтверждена'),
    ('Имитировать отказ', 'failure', 'payment_failed', 'Резерв отменён'),
  ]) {
    testWidgets('demo payment sends $outcome once while waiting', (
      tester,
    ) async {
      final response = Completer<http.Response>();
      final booking = {
        'booking_id': 'booking-1',
        'hold_expires_at': DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 5))
            .toIso8601String(),
        'currency': 'EUR',
        'pricing': {...studioPricing, 'payable_now': 610},
      };
      var payments = 0;
      var confirmed = false;
      final bookingKeys = <String>[];
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/properties/search':
            return reply(studioSearch);
          case '/api/v1/properties/$studioId':
            return reply(studioDetails);
          case '/api/v1/bookings':
            bookingKeys.add(request.headers['idempotency-key']!);
            return reply({
              ...booking,
              'booking_id': confirmed
                  ? 'booking-1'
                  : 'booking-${bookingKeys.length}',
              'status': confirmed ? 'confirmed' : 'pending_payment',
            }, status: confirmed ? 200 : 201);
          case '/api/v1/bookings/booking-1/demo-payment':
            payments++;
            expect(request.method, 'POST');
            expect(request.headers['authorization'], 'Bearer demo-token');
            expect(jsonDecode(request.body), {'outcome': outcome});
            return response.future;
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

      final openPayment = find.text('Перейти к тестовой оплате');
      expect(find.text('Номер зарезервирован'), findsOneWidget);
      expect(find.text(label), findsNothing);
      await tester.tap(openPayment);
      await tester.pumpAndSettle();
      expect(find.text('Тестовая оплата'), findsOneWidget);
      expect(find.text('Номер зарезервирован'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Номер зарезервирован'), findsOneWidget);
      expect(bookingKeys, hasLength(1));
      expect(payments, 0);

      await tester.tap(openPayment);
      await tester.pumpAndSettle();
      expect(find.text('К оплате сейчас'), findsOneWidget);
      expect(find.text('610 EUR'), findsOneWidget);
      final chosen = find.text(label);
      await tester.ensureVisible(chosen);
      await tester.tap(chosen);
      await tester.tap(chosen);
      await tester.pump();

      final success = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Имитировать оплату'),
      );
      final failure = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Имитировать отказ'),
      );
      expect(success.onPressed, isNull);
      expect(failure.onPressed, isNull);
      expect(payments, 1);

      confirmed = outcome == 'success';
      response.complete(reply({...booking, 'status': status}));
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.text('booking-1'), findsOneWidget);
      expect(find.text('Имитировать оплату'), findsNothing);
      expect(find.text('Имитировать отказ'), findsNothing);
      expect(find.textContaining('До конца резерва'), findsNothing);

      if (outcome == 'failure') {
        final renew = find.text('Зарезервировать снова');
        await tester.ensureVisible(renew);
        await tester.tap(renew);
        await tester.pumpAndSettle();
        expect(bookingKeys, hasLength(2));
        expect(bookingKeys.first, isNot(bookingKeys.last));
        expect(find.text('booking-2'), findsOneWidget);
        expect(find.text('Номер зарезервирован'), findsOneWidget);
      }

      if (confirmed) {
        await tester.tap(find.text('Вернуться к поиску'));
        await tester.pumpAndSettle();
        expect(find.text('Найти жильё'), findsOneWidget);
        final open = find.text('Открыть подтверждённую бронь');
        await tester.ensureVisible(open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(find.text('Бронь подтверждена'), findsOneWidget);
        expect(find.text('booking-1'), findsOneWidget);
        expect(bookingKeys, hasLength(2));
        expect(bookingKeys.first, bookingKeys.last);
      } else {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets(
    'a room conflict refreshes the property and lets the user pick another room',
    (tester) async {
      var detailsRequests = 0;
      final selectedRooms = <String>[];
      final client = MockClient((request) async {
        switch (request.url.path) {
          case '/api/v1/properties/search':
            return reply(studioSearch);
          case '/api/v1/properties/$studioId':
            if (++detailsRequests == 1) return reply(studioDetails);
            return reply({
              ...studioDetails,
              'rooms': [
                {
                  'room_id': 'room-2',
                  'name': 'Люкс',
                  'capacity': 2,
                  'pricing': studioPricing,
                },
              ],
            });
          case '/api/v1/bookings':
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            selectedRooms.add(body['room_id'] as String);
            if (selectedRooms.length == 1) {
              return reply({
                'error': 'room is not available for this stay',
              }, status: 409);
            }
            return reply({
              'booking_id': 'booking-2',
              'status': 'pending_payment',
              'hold_expires_at': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 5))
                  .toIso8601String(),
              'currency': 'USD',
              'pricing': studioPricing,
            }, status: 201);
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

      expect(find.text('Номер больше недоступен на эти даты'), findsOneWidget);
      await tester.tap(find.text('Выбрать другой номер'));
      await tester.pumpAndSettle();

      expect(detailsRequests, 2);
      expect(find.text('Студия'), findsNothing);
      expect(find.text('Люкс'), findsOneWidget);
      await tester.ensureVisible(reserve);
      await tester.tap(reserve);
      await tester.pumpAndSettle();

      expect(selectedRooms, ['room-1', 'room-2']);
      expect(find.text('Номер брони'), findsOneWidget);
      expect(find.text('booking-2'), findsOneWidget);
      expect(find.text('Номер зарезервирован'), findsOneWidget);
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
