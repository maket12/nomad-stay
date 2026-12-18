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
}

http.Response reply(Object data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);

Future<void> openApp(WidgetTester tester, http.Client client) async {
  addTearDown(client.close);
  await tester.pumpWidget(
    NomadStayApp(
      api: CatalogApi(baseUrl: Uri.parse('http://localhost'), client: client),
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
