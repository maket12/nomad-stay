import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'app.dart';
import 'catalog/catalog_api.dart';

void main() {
  const apiUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );
  const demoBookingToken = String.fromEnvironment('NOMADSTAY_DEMO_TOKEN');
  runApp(
    NomadStayApp(
      api: CatalogApi(
        baseUrl: Uri.parse(apiUrl),
        client: http.Client(),
        demoBookingToken: demoBookingToken,
      ),
    ),
  );
}
