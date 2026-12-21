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

  @override
  void initState() {
    super.initState();
    _details = widget.api.details(widget.property.id, widget.query);
  }

  Future<void> _openReservation(RoomOffer room) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReservationPage(
          roomName: room.name,
          query: widget.query,
          reserve: (renew) => widget.api.reserveOffer(
            widget.property.id,
            room,
            widget.query,
            renew: renew,
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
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
            onAction: () {
              final details = widget.api.details(
                widget.property.id,
                widget.query,
              );
              setState(() {
                _details = details;
              });
            },
          );
        }

        final details = snapshot.requireData;
        final property = details.property;
        final resumable = widget.api.resumableRooms(property.id, widget.query);
        final reservedRoomIds = resumable.map((room) => room.id).toSet();
        final available = details.rooms.where(
          (room) => !reservedRoomIds.contains(room.id),
        );
        final metrics = property.metrics;
        final textTheme = Theme.of(context).textTheme;
        return CatalogBody(
          children: [
            Text(property.title, style: textTheme.headlineSmall),
            const SizedBox(height: 6),
            Text(
              '${propertyTypeLabel(property.type)} · ${cityLabel(property.city)}',
            ),
            if (property.isDemo) const Text('Демонстрационный объект'),
            if (details.description.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(details.description),
            ],
            const SizedBox(height: 24),
            Text('Условия для работы', style: textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(wifiLabel(metrics.wifiDownloadMbps)),
            if (metrics.lastVerifiedAt case final verified?)
              Text('Замер от ${dateLabel(verified.toLocal())}'),
            if (metrics.wifiSource case final source?) Text(source),
            const SizedBox(height: 6),
            Text(workspaceLabel(metrics.hasVerifiedWorkspace)),
            if (resumable.isNotEmpty) ...[
              const SizedBox(height: 24),
              for (final room in resumable) ...[
                Text(room.name, style: textTheme.titleMedium),
                OutlinedButton(
                  onPressed: () => _openReservation(room),
                  child: const Text('Продолжить бронирование'),
                ),
              ],
            ],
            const SizedBox(height: 24),
            Text('Доступные номера', style: textTheme.titleLarge),
            Text(
              '${dateLabel(widget.query.checkIn)} — ${dateLabel(widget.query.checkOut)}',
            ),
            const SizedBox(height: 10),
            if (available.isEmpty)
              const Text('На выбранные даты нет доступных номеров'),
            for (final room in available)
              _RoomCard(
                key: ValueKey(room.id),
                room: room,
                currency: widget.currency,
                onReserve: () => _openReservation(room),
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
    required this.onReserve,
  });

  final RoomOffer room;
  final String currency;
  final VoidCallback onReserve;

  @override
  Widget build(BuildContext context) {
    final pricing = room.pricing;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(room.name, style: textTheme.titleMedium),
            Text('Вместимость до ${room.capacity} гостей'),
            const SizedBox(height: 12),
            _amount('За ночь', pricing.pricePerNight),
            _amount('Обязательные сборы', pricing.taxesAndFeesTotal),
            const Divider(height: 20),
            _amount(
              'За весь срок',
              pricing.finalTotalPrice,
              textTheme.titleMedium,
            ),
            _amount('К оплате сейчас', pricing.payableNow),
            if (pricing.payableAtProperty > 0)
              _amount('Оплата на месте', pricing.payableAtProperty),
            if (pricing.refundableDeposit > 0)
              _amount('Возвратный депозит', pricing.refundableDeposit),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onReserve,
              child: const Text('Зарезервировать'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _amount(String label, num amount, [TextStyle? style]) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(label, style: style)),
        const SizedBox(width: 12),
        Text(amountLabel(amount, currency), style: style),
      ],
    ),
  );
}
