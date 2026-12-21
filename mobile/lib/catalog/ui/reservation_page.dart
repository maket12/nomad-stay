import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';
import '../catalog_models.dart';
import 'catalog_widgets.dart';

class ReservationPage extends StatefulWidget {
  const ReservationPage({
    super.key,
    required this.roomName,
    required this.query,
    required this.reserve,
  });

  final String roomName;
  final SearchQuery query;
  final Future<BookingHold> Function(bool renew) reserve;

  @override
  State<ReservationPage> createState() => _ReservationPageState();
}

class _ReservationPageState extends State<ReservationPage> {
  late Future<BookingHold> _hold;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _hold = _reserve(renew: false);
  }

  Future<BookingHold> _reserve({required bool renew}) async {
    _timer?.cancel();
    final hold = await widget.reserve(renew);
    if (mounted &&
        hold.status == BookingStatus.pendingPayment &&
        hold.expiresAt.isAfter(DateTime.now())) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!hold.expiresAt.isAfter(DateTime.now())) timer.cancel();
        setState(() {});
      });
    }
    return hold;
  }

  void _retry(Future<BookingHold> shownRequest, {required bool renew}) {
    if (!identical(_hold, shownRequest)) return;
    final request = _reserve(renew: renew);
    setState(() {
      _hold = request;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Резерв номера')),
    body: FutureBuilder<BookingHold>(
      future: _hold,
      builder: (context, snapshot) {
        final shownRequest = _hold;
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Создание резерва',
            ),
          );
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          return CatalogNotice(
            icon: Icons.error_outline,
            title: 'Не удалось зарезервировать номер',
            message: error is CatalogException
                ? error.message
                : 'Не удалось прочитать ответ сервера. Попробуйте ещё раз',
            action: 'Повторить',
            onAction: () => _retry(shownRequest, renew: false),
          );
        }

        final hold = snapshot.requireData;
        final remaining = hold.expiresAt.difference(DateTime.now());
        final status =
            hold.status == BookingStatus.pendingPayment &&
                remaining <= Duration.zero
            ? BookingStatus.expired
            : hold.status;
        final textTheme = Theme.of(context).textTheme;
        final query = widget.query;
        return CatalogBody(
          children: [
            Text(widget.roomName, style: textTheme.headlineSmall),
            Text('${dateLabel(query.checkIn)} — ${dateLabel(query.checkOut)}'),
            Text('Гостей: ${query.guests}'),
            const SizedBox(height: 24),
            Text(switch (status) {
              BookingStatus.pendingPayment => 'Номер зарезервирован',
              BookingStatus.confirmed => 'Бронь подтверждена',
              BookingStatus.paymentFailed => 'Оплата не прошла',
              BookingStatus.expired => 'Срок резерва истёк',
            }, style: textTheme.titleLarge),
            if (status == BookingStatus.pendingPayment)
              Text('До конца резерва ${_countdown(remaining)}'),
            const SizedBox(height: 16),
            const Text('Подтверждённая сумма за весь срок'),
            Text(
              amountLabel(hold.pricing.finalTotalPrice, hold.currency),
              style: textTheme.titleLarge,
            ),
            if (status == BookingStatus.expired ||
                status == BookingStatus.paymentFailed) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => _retry(shownRequest, renew: true),
                child: const Text('Зарезервировать снова'),
              ),
            ],
          ],
        );
      },
    ),
  );
}

String _countdown(Duration remaining) {
  final seconds =
      (remaining.inMicroseconds + Duration.microsecondsPerSecond - 1) ~/
      Duration.microsecondsPerSecond;
  final minutesLabel = (seconds ~/ 60).toString().padLeft(2, '0');
  final secondsLabel = (seconds % 60).toString().padLeft(2, '0');
  return '$minutesLabel:$secondsLabel';
}
