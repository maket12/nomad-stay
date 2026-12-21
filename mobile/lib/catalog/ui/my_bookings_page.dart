import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';
import '../catalog_models.dart';
import 'catalog_widgets.dart';
import 'login_page.dart';

class MyBookingsPage extends StatefulWidget {
  const MyBookingsPage({super.key, required this.api});

  final CatalogApi api;

  @override
  State<MyBookingsPage> createState() => _MyBookingsPageState();
}

class _MyBookingsPageState extends State<MyBookingsPage> {
  late Future<List<BookingSummary>> _bookings;

  @override
  void initState() {
    super.initState();
    _bookings = widget.api.myBookings();
  }

  void _reload() {
    setState(() {
      _bookings = widget.api.myBookings();
    });
  }

  Future<void> _signInAndReload(String? message) async {
    final loggedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => LoginPage(api: widget.api, initialMessage: message),
      ),
    );
    if (loggedIn == true && mounted) {
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои брони'),
        actions: [
          IconButton(
            onPressed: _reload,
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<List<BookingSummary>>(
        future: _bookings,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Загрузка броней',
              ),
            );
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final sessionExpired = error is SessionExpiredException;
            return CatalogNotice(
              icon: Icons.error_outline,
              title: sessionExpired
                  ? 'Требуется повторный вход'
                  : 'Не удалось загрузить брони',
              message: error is CatalogException
                  ? error.message
                  : 'Не удалось прочитать ответ сервера. Попробуйте ещё раз',
              action: sessionExpired ? 'Войти снова' : 'Повторить',
              onAction: sessionExpired
                  ? () => _signInAndReload(error.message)
                  : _reload,
            );
          }

          final items = snapshot.requireData;
          if (items.isEmpty) {
            return CatalogNotice(
              icon: Icons.bookmark_border_rounded,
              title: 'У вас пока нет броней',
              message: 'Найдите жильё и создайте первую бронь',
              action: 'Обновить',
              onAction: _reload,
            );
          }

          return CatalogBody(
            children: [
              for (final booking in items)
                Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${dateLabel(booking.checkIn)} — ${dateLabel(booking.checkOut)}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            _StatusBadge(status: booking.status),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          amountLabel(
                            booking.pricing.finalTotalPrice,
                            booking.currency,
                          ),
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Гостей: ${booking.guests} · № ${booking.id}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final BookingStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (label, bg, fg) = switch (status) {
      BookingStatus.confirmed => (
        'Подтверждена',
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      BookingStatus.pendingPayment => (
        'Ожидает оплаты',
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      BookingStatus.paymentFailed => (
        'Резерв отменён',
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
      BookingStatus.expired => (
        'Срок истёк',
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}
