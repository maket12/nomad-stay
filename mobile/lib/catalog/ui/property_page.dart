import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';
import '../catalog_models.dart';
import 'catalog_widgets.dart';
import 'reservation_page.dart';

class PropertyPage extends StatefulWidget {
  const PropertyPage({
    super.key,
    required this.api,
    required this.query,
    required this.property,
    required this.currency,
  });

  final CatalogApi api;
  final SearchQuery query;
  final CatalogProperty property;
  final String currency;

  @override
  State<PropertyPage> createState() => _PropertyPageState();
}

class _PropertyPageState extends State<PropertyPage> {
  late Future<PropertyDetails> _details;
  bool _openingReservation = false;

  @override
  void initState() {
    super.initState();
    _details = widget.api.details(widget.property.id, widget.query);
  }

  void _refreshDetails() {
    final details = widget.api.details(widget.property.id, widget.query);
    setState(() {
      _details = details;
    });
  }

  Future<void> _openReservation(RoomOffer room) async {
    if (_openingReservation) return;
    _openingReservation = true;
    final attempt = widget.api.reservationFor(
      widget.property.title,
      room,
      widget.query,
    );
    try {
      final chooseAnotherRoom = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => ReservationPage(api: widget.api, attempt: attempt),
        ),
      );
      if (mounted && chooseAnotherRoom == true) _refreshDetails();
    } finally {
      _openingReservation = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('О жилье')),
    body: FutureBuilder<PropertyDetails>(
      future: _details,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Загрузка карточки',
            ),
          );
        }
        if (snapshot.hasError) {
          return CatalogNotice(
            icon: Icons.cloud_off_outlined,
            title: 'Не удалось открыть карточку',
            message: catalogError(snapshot.error),
            action: 'Повторить',
            onAction: _refreshDetails,
          );
        }

        final details = snapshot.requireData;
        final property = details.property;
        final metrics = property.metrics;
        final textTheme = Theme.of(context).textTheme;
        final muted = textTheme.bodySmall?.copyWith(color: catalogMuted);
        final query = widget.query;
        final nights = stayNights(query.checkIn, query.checkOut);
        final singleRoom = details.rooms.length == 1
            ? details.rooms.single
            : null;
        return CatalogBody(
          footer: singleRoom == null
              ? null
              : FilledButton(
                  onPressed: () => _openReservation(singleRoom),
                  child: const Text('Зарезервировать'),
                ),
          children: [
            if (property.isDemo) ...[
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: CatalogTag('Демообъект'),
              ),
              const SizedBox(height: 14),
            ],
            Text(
              property.title,
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              details.description.isEmpty
                  ? '${propertyTypeLabel(property.type)} · ${cityLabel(property.city)}'
                  : details.description,
              style: textTheme.bodyMedium?.copyWith(color: catalogMuted),
            ),
            const SizedBox(height: 24),
            CatalogPanel(
              color: catalogMint,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    wifiLabel(metrics.wifiDownloadMbps),
                    style: textTheme.headlineSmall?.copyWith(
                      color: catalogGreen,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (metrics.wifiSource != null ||
                      metrics.lastVerifiedAt != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Wrap(
                        spacing: 4,
                        children: [
                          if (metrics.wifiSource case final source?)
                            Text(source, style: muted),
                          if (metrics.lastVerifiedAt case final verified?)
                            Text(
                              shortDateLabel(verified.toLocal()),
                              style: muted,
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    workspaceLabel(metrics.hasVerifiedWorkspace),
                    style: textTheme.bodyMedium?.copyWith(
                      color: catalogGreen,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 34),
            Text(
              singleRoom == null ? 'Доступные номера' : 'Доступный номер',
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '${stayDateLabel(query.checkIn, query.checkOut)} · '
              '${guestCountLabel(query.guests)}',
              style: muted,
            ),
            const SizedBox(height: 14),
            if (details.rooms.isEmpty) ...[
              const Text('На выбранные даты нет доступных номеров'),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () =>
                    Navigator.of(context).popUntil((route) => route.isFirst),
                child: const Text('Изменить поиск'),
              ),
            ],
            for (final room in details.rooms)
              _RoomCard(
                key: ValueKey(room.id),
                room: room,
                currency: widget.currency,
                nights: nights,
                onReserve: singleRoom == null
                    ? () => _openReservation(room)
                    : null,
              ),
          ],
        );
      },
    ),
  );
}

class _RoomCard extends StatelessWidget {
  const _RoomCard({
    super.key,
    required this.room,
    required this.currency,
    required this.nights,
    required this.onReserve,
  });

  final RoomOffer room;
  final String currency;
  final int nights;
  final VoidCallback? onReserve;

  @override
  Widget build(BuildContext context) {
    final pricing = room.pricing;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CatalogPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              room.name,
              style: textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              'Вместимость до ${room.capacity} чел.',
              style: textTheme.bodySmall?.copyWith(color: catalogMuted),
            ),
            const SizedBox(height: 8),
            _amount('За ночь', pricing.pricePerNight),
            _amount('Сборы за весь срок', pricing.taxesAndFeesTotal),
            const Divider(height: 20),
            _amount(
              'За ${nightCountLabel(nights)}',
              pricing.finalTotalPrice,
              textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            _amount('К оплате сейчас', pricing.payableNow),
            if (pricing.payableAtProperty > 0)
              _amount('Оплата на месте', pricing.payableAtProperty),
            if (pricing.refundableDeposit > 0)
              _amount('Возвратный депозит', pricing.refundableDeposit),
            if (onReserve != null) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onReserve,
                child: const Text('Зарезервировать'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _amount(String label, num amount, [TextStyle? style]) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: style ?? const TextStyle(color: catalogMuted),
          ),
        ),
        const SizedBox(width: 12),
        Text(amountLabel(amount, currency), style: style),
      ],
    ),
  );
}
