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
    appBar: AppBar(title: const Text('Варианты жилья')),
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

        return CatalogBody(
          children: [
            Text(
              cityLabel(widget.query.city),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text('Вариантов ${result.totalFound}  •  Ночей ${result.nights}'),
            const SizedBox(height: 16),
            for (final item in result.items)
              _SearchCard(
                item: item,
                currency: result.currency,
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

class _SearchCard extends StatelessWidget {
  const _SearchCard({
    required this.item,
    required this.currency,
    required this.onOpen,
  });

  final SearchItem item;
  final String currency;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final property = item.property;
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      property.title,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              Text(propertyTypeLabel(property.type)),
              const SizedBox(height: 12),
              Text(wifiLabel(property.metrics.wifiDownloadMbps)),
              Text(workspaceLabel(property.metrics.hasVerifiedWorkspace)),
              const SizedBox(height: 12),
              Text(
                amountLabel(item.pricing.finalTotalPrice, currency),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.primary,
                ),
              ),
              Text(property.isDemo ? 'За весь срок · Демо' : 'За весь срок'),
            ],
          ),
        ),
      ),
    );
  }
}
