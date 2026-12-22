import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';
import '../catalog_models.dart';
import 'catalog_widgets.dart';
import 'login_page.dart';

class ReservationPage extends StatefulWidget {
  const ReservationPage({super.key, required this.api, required this.attempt});

  final CatalogApi api;
  final ReservationAttempt attempt;

  @override
  State<ReservationPage> createState() => _ReservationPageState();
}

class _ReservationPageState extends State<ReservationPage> {
  late Future<BookingHold> _hold;
  Timer? _timer;
  BookingHold? _paymentResult;
  DemoPaymentOutcome? _submittedOutcome;
  CatalogException? _paymentError;
  bool _isSubmittingPayment = false;

  @override
  void initState() {
    super.initState();
    _hold = Future.microtask(() => _reserve(renew: false));
  }

  Future<BookingHold> _reserve({required bool renew}) async {
    _timer?.cancel();
    final hold = await widget.api.reserveAttempt(widget.attempt, renew: renew);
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
    if (_isSubmittingPayment || !identical(_hold, shownRequest)) return;
    final request = _reserve(renew: renew);
    setState(() {
      _hold = request;
      _paymentResult = null;
      _submittedOutcome = null;
      _paymentError = null;
    });
  }

  Future<void> _submitPayment(
    BookingHold hold,
    DemoPaymentOutcome outcome,
  ) async {
    if (_isSubmittingPayment || _paymentResult != null) return;
    setState(() {
      _submittedOutcome = outcome;
      _paymentError = null;
      _isSubmittingPayment = true;
    });

    try {
      final result = await widget.api.payForAttempt(
        widget.attempt,
        hold.id,
        outcome,
      );
      if (!mounted) return;
      _timer?.cancel();
      setState(() {
        _paymentResult = result;
        _isSubmittingPayment = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _paymentError = error is CatalogException
            ? error
            : const CatalogException('Не удалось прочитать результат оплаты');
        _isSubmittingPayment = false;
      });
    }
  }

  Future<bool> _signInAgain(String message) async {
    final loggedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => LoginPage(api: widget.api, initialMessage: message),
      ),
    );
    if (!mounted || loggedIn != true) return false;
    if (!widget.api.canAccessReservation(widget.attempt)) {
      Navigator.of(context).pop(true);
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Статус брони')),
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
          final roomUnavailable = error is RoomUnavailableException;
          final sessionExpired = error is SessionExpiredException;
          return CatalogNotice(
            icon: Icons.error_outline,
            title: sessionExpired
                ? 'Требуется повторный вход'
                : 'Не удалось зарезервировать номер',
            message: error is CatalogException
                ? error.message
                : 'Не удалось прочитать ответ сервера. Попробуйте ещё раз',
            action: sessionExpired
                ? 'Войти снова'
                : roomUnavailable
                ? 'Выбрать другой номер'
                : 'Повторить',
            onAction: sessionExpired
                ? () async {
                    if (await _signInAgain(error.message) && mounted) {
                      _retry(shownRequest, renew: false);
                    }
                  }
                : roomUnavailable
                ? () => Navigator.of(context).pop(true)
                : () => _retry(shownRequest, renew: false),
          );
        }

        final hold = _paymentResult ?? snapshot.requireData;
        final remaining = hold.expiresAt.difference(DateTime.now());
        final status =
            hold.status == BookingStatus.pendingPayment &&
                remaining <= Duration.zero
            ? BookingStatus.expired
            : hold.status;
        final textTheme = Theme.of(context).textTheme;
        final query = widget.attempt.query;
        final paymentError = _paymentError;
        return CatalogBody(
          children: [
            Text(widget.attempt.room.name, style: textTheme.headlineSmall),
            Text('${dateLabel(query.checkIn)} — ${dateLabel(query.checkOut)}'),
            Text('Гостей: ${query.guests}'),
            const SizedBox(height: 12),
            const Text('Номер брони'),
            SelectableText(hold.id),
            const SizedBox(height: 24),
            Text(switch (status) {
              BookingStatus.pendingPayment => 'Номер зарезервирован',
              BookingStatus.confirmed => 'Бронь подтверждена',
              BookingStatus.paymentFailed => 'Резерв отменён',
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
            if (status == BookingStatus.pendingPayment ||
                _isSubmittingPayment ||
                paymentError != null) ...[
              const SizedBox(height: 24),
              Text('Тестовая оплата', style: textTheme.titleLarge),
              const Text('К оплате сейчас'),
              Text(
                amountLabel(hold.pricing.payableNow, hold.currency),
                style: textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (paymentError != null) ...[
                Text(paymentError.message),
                OutlinedButton(
                  onPressed: () async {
                    if (paymentError is SessionExpiredException &&
                        !await _signInAgain(paymentError.message)) {
                      return;
                    }
                    if (mounted) await _submitPayment(hold, _submittedOutcome!);
                  },
                  child: Text(
                    paymentError is SessionExpiredException
                        ? 'Войти снова'
                        : 'Повторить отправку',
                  ),
                ),
              ] else ...[
                FilledButton(
                  onPressed: _isSubmittingPayment
                      ? null
                      : () => _submitPayment(hold, DemoPaymentOutcome.success),
                  child: const Text('Оплатить'),
                ),
                OutlinedButton(
                  onPressed: _isSubmittingPayment
                      ? null
                      : () => _submitPayment(hold, DemoPaymentOutcome.failure),
                  child: const Text('Отменить резерв'),
                ),
                if (_isSubmittingPayment) const Text('Отправляем результат…'),
              ],
            ],
            if (!_isSubmittingPayment &&
                paymentError == null &&
                (status == BookingStatus.expired ||
                    status == BookingStatus.paymentFailed)) ...[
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
