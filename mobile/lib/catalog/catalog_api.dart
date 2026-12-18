import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'catalog_models.dart';

class CatalogApi {
  CatalogApi({required this._baseUrl, required this._client});

  final Uri _baseUrl;
  final http.Client _client;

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
    final http.Response response;
    try {
      response = await request.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const CatalogException('Сервер долго отвечает. Попробуйте ещё раз');
    } on http.ClientException {
      throw const CatalogException('Нет соединения с сервером каталога');
    }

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
}

class CatalogException implements Exception {
  const CatalogException(this.message);

  final String message;
}
