import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nomad_stay/catalog/catalog_api.dart';
import 'package:nomad_stay/catalog/catalog_models.dart';

void main() {
  final baseUrl = Platform.environment['NOMADSTAY_API_TEST_URL'];

  test(
    'search and details agree on the price from the running Go API',
    () async {
      final client = http.Client();
      addTearDown(client.close);
      final api = CatalogApi(baseUrl: Uri.parse(baseUrl!), client: client);
      final query = SearchQuery(
        city: 'Ho Chi Minh City',
        checkIn: DateTime(2027, 1, 15),
        checkOut: DateTime(2027, 1, 25),
        guests: 2,
        maxTotalPrice: 625,
        minWifiMbps: 50,
        hasVerifiedWorkspace: true,
      );

      final search = await api.search(query);
      expect(search.currency, 'USD');
      expect(search.nights, 10);
      final studio = search.items.single;
      expect(studio.property.title, 'Saigon Work Studio');
      expect(studio.pricing.finalTotalPrice, 625);

      final details = await api.details(studio.property.id, query);
      expect(details.property.metrics.wifiDownloadMbps, 115);
      expect(
        details.rooms.map((room) => room.pricing.finalTotalPrice),
        contains(studio.pricing.finalTotalPrice),
      );
    },
    skip: baseUrl == null
        ? 'Set NOMADSTAY_API_TEST_URL to a seeded Go API'
        : false,
  );
}
