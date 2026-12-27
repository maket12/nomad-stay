import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';
import '../catalog_models.dart';
import 'catalog_widgets.dart';
import 'login_page.dart';

const _paymentNoticeColor = Color(0xFFF8EDDD);
const _paymentNoticeInk = Color(0xFF77461E);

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
  bool _showPayment = false;

  String get _dates {
    final query = widget.attempt.query;
    return stayDateLabel(query.checkIn, query.checkOut);
  }

  String get _guests => guestCountLabel(widget.attempt.query.guests);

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
      _showPayment = false;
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
        _showPayment = false;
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

  void _openPayment() {
    setState(() => _showPayment = true);
  }

  void _closePayment() {
    if (_isSubmittingPayment) return;
    setState(() => _showPayment = false);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<BookingHold>(
    future: _hold,
    builder: (context, snapshot) {
      final shownRequest = _hold;
      const reserveTitle = 'Резерв номера';
      if (snapshot.connectionState != ConnectionState.done) {
        return Scaffold(
          appBar: AppBar(title: const Text(reserveTitle)),
          body: const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Создание резерва',
            ),
          ),
        );
      }
      if (snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(title: const Text(reserveTitle)),
          body: _reservationError(snapshot.error, shownRequest),
        );
      }

      final hold = _paymentResult ?? snapshot.requireData;
      final remaining = hold.expiresAt.difference(DateTime.now());
      final status =
          hold.status == BookingStatus.pendingPayment &&
              remaining <= Duration.zero
          ? BookingStatus.expired
          : hold.status;
      final pending = status == BookingStatus.pendingPayment;
      final paymentUnresolved = !pending && _paymentError != null;
      final showPayment =
          paymentUnresolved ||
          (_showPayment && (pending || _isSubmittingPayment));

      return PopScope<bool>(
        canPop: !showPayment || (paymentUnresolved && !_isSubmittingPayment),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && showPayment) _closePayment();
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              showPayment
                  ? 'Тестовая оплата'
                  : pending
                  ? reserveTitle
                  : 'Статус брони',
            ),
          ),
          body: showPayment
              ? _paymentView(context, hold)
              : pending
              ? _reserveView(context, hold, remaining)
              : _resultView(context, hold, status, shownRequest),
        ),
      );
    },
  );

  Widget _reservationError(Object? error, Future<BookingHold> shownRequest) {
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

  Widget _reserveView(
    BuildContext context,
    BookingHold hold,
    Duration remaining,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final attempt = widget.attempt;
    final nights = stayNights(attempt.query.checkIn, attempt.query.checkOut);
    final pricing = hold.pricing;
    return CatalogBody(
      key: const ValueKey('reservation'),
      footer: FilledButton(
        onPressed: _openPayment,
        child: const Text('Перейти к тестовой оплате'),
      ),
      children: [
        Text('Номер зарезервирован', style: textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(
          '${attempt.propertyTitle} · ${attempt.room.name}',
          style: textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        Text(
          '$_dates · $_guests',
          style: textTheme.bodyMedium?.copyWith(color: catalogMuted),
        ),
        const SizedBox(height: 28),
        CatalogPanel(
          color: _paymentNoticeColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'До конца резерва',
                style: textTheme.titleSmall?.copyWith(color: _paymentNoticeInk),
              ),
              const SizedBox(height: 8),
              Text(
                _countdown(remaining),
                style: textTheme.headlineMedium?.copyWith(
                  color: _paymentNoticeInk,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        Text('Стоимость', style: textTheme.titleLarge),
        const SizedBox(height: 12),
        _PriceRow(
          'Проживание, ${nightCountLabel(nights)}',
          amountLabel(
            pricing.finalTotalPrice - pricing.taxesAndFeesTotal,
            hold.currency,
          ),
        ),
        _PriceRow(
          'Обязательные сборы',
          amountLabel(pricing.taxesAndFeesTotal, hold.currency),
        ),
        const Divider(),
        _PriceRow(
          'За весь срок',
          amountLabel(pricing.finalTotalPrice, hold.currency),
          emphasized: true,
        ),
        ..._propertyPayments(hold),
        const Divider(height: 24),
        _PriceRow(
          'К оплате сейчас',
          amountLabel(pricing.payableNow, hold.currency),
          emphasized: true,
        ),
        const SizedBox(height: 20),
        _BookingNumber(hold.id),
      ],
    );
  }

  Widget _paymentView(BuildContext context, BookingHold hold) {
    final textTheme = Theme.of(context).textTheme;
    final paymentError = _paymentError;
    final pricing = hold.pricing;
    return CatalogBody(
      key: const ValueKey('payment'),
      footer: paymentError == null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: _isSubmittingPayment
                      ? null
                      : () => _submitPayment(hold, DemoPaymentOutcome.success),
                  child: const Text('Имитировать оплату'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _isSubmittingPayment
                      ? null
                      : () => _submitPayment(hold, DemoPaymentOutcome.failure),
                  child: const Text('Имитировать отказ'),
                ),
              ],
            )
          : FilledButton(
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
      children: [
        Text('К оплате сейчас', style: textTheme.titleLarge),
        const SizedBox(height: 12),
        Text(
          amountLabel(pricing.payableNow, hold.currency),
          style: textTheme.displaySmall?.copyWith(
            color: catalogGreen,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'За весь срок — ${amountLabel(pricing.finalTotalPrice, hold.currency)}',
          style: textTheme.titleSmall,
        ),
        const SizedBox(height: 20),
        const Divider(height: 24),
        ..._propertyPayments(hold),
        const SizedBox(height: 32),
        CatalogPanel(
          color: _paymentNoticeColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Тестовый платёж',
                style: textTheme.titleSmall?.copyWith(
                  color: _paymentNoticeInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Списания не будет. Можно проверить успешную оплату или отказ',
                style: textTheme.bodyMedium?.copyWith(color: _paymentNoticeInk),
              ),
            ],
          ),
        ),
        if (paymentError != null) ...[
          const SizedBox(height: 16),
          Text(
            paymentError.message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (_isSubmittingPayment) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: const Text('Отправляем результат…'),
          ),
        ],
      ],
    );
  }

  Widget _resultView(
    BuildContext context,
    BookingHold hold,
    BookingStatus status,
    Future<BookingHold> shownRequest,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final attempt = widget.attempt;
    final confirmed = status == BookingStatus.confirmed;
    final badge = switch (status) {
      BookingStatus.confirmed => 'Оплата прошла',
      BookingStatus.paymentFailed => 'Оплата отклонена',
      BookingStatus.expired => 'Резерв истёк',
      BookingStatus.pendingPayment => 'Ожидает оплаты',
    };
    final title = switch (status) {
      BookingStatus.confirmed => 'Бронь подтверждена',
      BookingStatus.paymentFailed => 'Резерв отменён',
      BookingStatus.expired => 'Срок резерва истёк',
      BookingStatus.pendingPayment => 'Номер зарезервирован',
    };
    final ink = confirmed ? catalogGreen : _paymentNoticeInk;
    void returnToSearch() =>
        Navigator.of(context).popUntil((route) => route.isFirst);
    return CatalogBody(
      key: const ValueKey('booking-result'),
      footer: confirmed
          ? FilledButton(
              onPressed: returnToSearch,
              child: const Text('Вернуться к поиску'),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton(
                  onPressed: () => _retry(shownRequest, renew: true),
                  child: const Text('Зарезервировать снова'),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: returnToSearch,
                  child: const Text('Вернуться к поиску'),
                ),
              ],
            ),
      children: [
        CatalogPanel(
          color: confirmed ? catalogMint : _paymentNoticeColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Text(
                    badge,
                    style: textTheme.labelMedium?.copyWith(color: ink),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: textTheme.headlineMedium?.copyWith(color: ink),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        Text(attempt.propertyTitle, style: textTheme.titleLarge),
        const SizedBox(height: 10),
        Text(
          '${attempt.room.name} · $_guests',
          style: textTheme.bodyMedium?.copyWith(color: catalogMuted),
        ),
        const SizedBox(height: 10),
        Text(_dates, style: textTheme.titleSmall),
        const SizedBox(height: 16),
        const Divider(height: 28),
        _BookingNumber(hold.id),
        const SizedBox(height: 20),
        _PriceRow(
          'За весь срок',
          amountLabel(hold.pricing.finalTotalPrice, hold.currency),
          emphasized: true,
        ),
        ..._propertyPayments(hold),
      ],
    );
  }

  List<Widget> _propertyPayments(BookingHold hold) => [
    _PriceRow(
      'Оплата на месте',
      amountLabel(hold.pricing.payableAtProperty, hold.currency),
    ),
    _PriceRow(
      'Возвратный депозит',
      amountLabel(hold.pricing.refundableDeposit, hold.currency),
    ),
  ];
}

class _PriceRow extends StatelessWidget {
  const _PriceRow(this.label, this.amount, {this.emphasized = false});

  final String label;
  final String amount;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final valueStyle = emphasized
        ? textTheme.titleMedium
        : textTheme.titleSmall;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: Text(
              label,
              style: emphasized
                  ? valueStyle
                  : textTheme.bodyMedium?.copyWith(color: catalogMuted),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(amount, textAlign: TextAlign.end, style: valueStyle),
          ),
        ],
      ),
    );
  }
}

class _BookingNumber extends StatelessWidget {
  const _BookingNumber(this.id);

  final String id;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Номер брони',
          style: textTheme.bodyMedium?.copyWith(color: catalogMuted),
        ),
        const SizedBox(height: 4),
        SelectableText(id, style: textTheme.titleMedium),
      ],
    );
  }
}

String _countdown(Duration remaining) {
  final seconds =
      (remaining.inMicroseconds + Duration.microsecondsPerSecond - 1) ~/
      Duration.microsecondsPerSecond;
  final minutesLabel = (seconds ~/ 60).toString().padLeft(2, '0');
  final secondsLabel = (seconds % 60).toString().padLeft(2, '0');
  return '$minutesLabel:$secondsLabel';
}
