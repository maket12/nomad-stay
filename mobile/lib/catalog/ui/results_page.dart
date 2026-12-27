import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';
import '../catalog_models.dart';
import 'catalog_widgets.dart';
import 'property_page.dart';

class ResultsPage extends StatefulWidget {
  const ResultsPage({super.key, required this.api, required this.query});

  final CatalogApi api;
  final SearchQuery query;

  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> {
  late Future<SearchResult> _result;

  @override
  void initState() {
    super.initState();
    _result = widget.api.search(widget.query);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Результаты')),
    body: FutureBuilder<SearchResult>(
      future: _result,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(semanticsLabel: 'Поиск вариантов'),
          );
        }
        if (snapshot.hasError) {
          return CatalogNotice(
            icon: Icons.cloud_off_outlined,
            title: 'Не удалось загрузить варианты',
            message: catalogError(snapshot.error),
            action: 'Повторить',
            onAction: () {
              final result = widget.api.search(widget.query);
              setState(() {
                _result = result;
              });
            },
          );
        }

        final result = snapshot.requireData;
        if (result.items.isEmpty) {
          return CatalogNotice(
            icon: Icons.search_off_outlined,
            title: 'Подходящих вариантов нет',
            message: 'Попробуйте другие даты или измените фильтры',
            action: 'Изменить поиск',
            onAction: () => Navigator.of(context).pop(),
          );
        }

        final query = widget.query;
        final city = cityLabel(query.city);
        final textTheme = Theme.of(context).textTheme;
        return CatalogBody(
          footer: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Изменить поиск'),
          ),
          children: [
            Text(
              city == 'Хошимин' ? 'Жильё в Хошимине' : 'Жильё · $city',
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${stayDateLabel(query.checkIn, query.checkOut)} · '
              '${guestCountLabel(query.guests)} · ${nightCountLabel(result.nights)}',
              style: textTheme.bodySmall?.copyWith(color: catalogMuted),
            ),
            if (query.minWifiMbps != null ||
                query.hasVerifiedWorkspace ||
                query.maxTotalPrice != null) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (query.minWifiMbps case final wifi?)
                    CatalogTag('Wi-Fi от $wifi Мбит/с'),
                  if (query.hasVerifiedWorkspace)
                    const CatalogTag('Рабочее место'),
                  if (query.maxTotalPrice case final budget?)
                    CatalogTag('До ${amountLabel(budget, result.currency)}'),
                ],
              ),
            ],
            const SizedBox(height: 28),
            Text(
              _resultCount(result.totalFound),
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            for (final item in result.items)
              _SearchCard(
                item: item,
                currency: result.currency,
                nights: result.nights,
                onOpen: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PropertyPage(
                      api: widget.api,
                      query: widget.query,
                      property: item.property,
                      currency: result.currency,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

String _resultCount(int count) {
  final ending = count % 10;
  final suffix = switch (ending) {
    _ when count % 100 >= 11 && count % 100 <= 14 => 'подходящих вариантов',
    1 => 'подходящий вариант',
    2 || 3 || 4 => 'подходящих варианта',
    _ => 'подходящих вариантов',
  };
  return '$count $suffix';
}

class _SearchCard extends StatelessWidget {
  const _SearchCard({
    required this.item,
    required this.currency,
    required this.nights,
    required this.onOpen,
  });

  final SearchItem item;
  final String currency;
  final int nights;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final property = item.property;
    final metrics = property.metrics;
    final speed = metrics.wifiDownloadMbps;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CatalogPanel(
            color: catalogMint,
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: catalogGreen),
              child: Row(
                children: [
                  if (speed != null) ...[
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$speed',
                            style: textTheme.headlineLarge?.copyWith(
                              color: catalogGreen,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Text('Мбит/с'),
                        ],
                      ),
                    ),
                    const SizedBox(width: 20),
                  ],
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          speed == null
                              ? wifiLabel(speed)
                              : metrics.lastVerifiedAt == null
                              ? 'Скорость Wi-Fi'
                              : 'Wi-Fi измерен',
                        ),
                        Text(workspaceLabel(metrics.hasVerifiedWorkspace)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    property.title,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${propertyTypeLabel(property.type)}'
                    '${property.isDemo ? ' · демообъект' : ''}',
                    style: textTheme.bodySmall?.copyWith(color: catalogMuted),
                  ),
                  const Divider(height: 24),
                  Text(
                    amountLabel(item.pricing.finalTotalPrice, currency),
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'За ${nightCountLabel(nights)}, включая сборы',
                    style: textTheme.bodySmall?.copyWith(color: catalogMuted),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            child: FilledButton(
              onPressed: onOpen,
              child: const Text('Посмотреть жильё'),
            ),
          ),
        ],
      ),
    );
  }
}
