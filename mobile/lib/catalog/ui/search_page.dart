import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';
import '../catalog_models.dart';
import 'catalog_widgets.dart';
import 'login_page.dart';
import 'my_bookings_page.dart';
import 'reservation_page.dart';
import 'results_page.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.api});

  final CatalogApi api;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _form = GlobalKey<FormState>();
  final _city = TextEditingController(text: 'Хошимин');
  final _guests = TextEditingController(text: '2');
  final _budget = TextEditingController();
  final _wifi = TextEditingController();
  var _dates = DateTimeRange(
    start: DateTime(2027, 1, 15),
    end: DateTime(2027, 1, 25),
  );
  var _needsWorkspace = false;
  var _invalidDates = false;
  var _openingReservation = false;

  double? get _maxTotal =>
      double.tryParse(_budget.text.replaceAll(',', '.').trim());
  int? get _minWifi => int.tryParse(_wifi.text.trim());

  @override
  void dispose() {
    _city.dispose();
    _guests.dispose();
    _budget.dispose();
    _wifi.dispose();
    super.dispose();
  }

  Future<void> _selectDates() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final firstDemoDate = DateTime(2027, 1, 1);
    final selected = await showDateRangePicker(
      context: context,
      firstDate: today.isBefore(firstDemoDate) ? today : firstDemoDate,
      lastDate: DateTime(today.year + 2, 12, 31),
      initialDateRange: _dates,
      helpText: 'Даты проживания',
    );
    if (!mounted || selected == null) {
      return;
    }
    setState(() {
      _dates = selected;
      _invalidDates = false;
    });
  }

  void _search() {
    if (!_form.currentState!.validate()) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Проверьте параметры поиска')),
        );
      return;
    }
    if (!_dates.end.isAfter(_dates.start)) {
      setState(() => _invalidDates = true);
      return;
    }

    FocusScope.of(context).unfocus();
    final city = _city.text.trim();
    final query = SearchQuery(
      city: city.toLowerCase() == 'хошимин' ? 'Ho Chi Minh City' : city,
      checkIn: _dates.start,
      checkOut: _dates.end,
      guests: int.parse(_guests.text.trim()),
      maxTotalPrice: _maxTotal,
      minWifiMbps: _minWifi,
      hasVerifiedWorkspace: _needsWorkspace,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ResultsPage(api: widget.api, query: query),
      ),
    );
  }

  Future<void> _resumeReservation(ReservationAttempt attempt) async {
    if (_openingReservation) return;
    _openingReservation = true;
    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => ReservationPage(api: widget.api, attempt: attempt),
        ),
      );
    } finally {
      _openingReservation = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nights = stayNights(_dates.start, _dates.end);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'NomadStay',
          style: theme.appBarTheme.titleTextStyle?.copyWith(
            color: catalogGreen,
          ),
        ),
        actions: [
          ValueListenableBuilder<AuthSession?>(
            valueListenable: widget.api.session,
            builder: (context, session, _) {
              if (session == null) {
                return TextButton.icon(
                  onPressed: () => Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => LoginPage(api: widget.api),
                    ),
                  ),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Войти'),
                );
              }
              return PopupMenuButton<String>(
                tooltip: session.email,
                icon: const Icon(Icons.account_circle_outlined),
                onSelected: (value) {
                  if (value == 'bookings') {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => MyBookingsPage(api: widget.api),
                      ),
                    );
                  } else if (value == 'logout') {
                    widget.api.logout();
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem<String>(
                    enabled: false,
                    child: Text(session.email),
                  ),
                  const PopupMenuItem<String>(
                    value: 'bookings',
                    child: Text('Мои брони'),
                  ),
                  const PopupMenuItem<String>(
                    value: 'logout',
                    child: Text('Выйти'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: CatalogBody(
          footer: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(height: 1),
              const SizedBox(height: 12),
              Text(
                '${nightCountLabel(nights)} · цены в USD',
                style: theme.textTheme.bodySmall?.copyWith(color: catalogMuted),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _search,
                child: const Text('Найти жильё'),
              ),
            ],
          ),
          children: [
            CatalogPanel(
              color: catalogGreen,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Жильё для\nудалённой работы',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Найдите жильё с подходящим Wi-Fi и рабочим местом',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: catalogMint,
                    ),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<List<ReservationAttempt>>(
              valueListenable: widget.api.activeReservations,
              builder: (context, attempts, child) => Column(
                children: [
                  for (final attempt in attempts)
                    ListTile(
                      title: Text(
                        attempt.isConfirmed
                            ? 'Открыть подтверждённую бронь'
                            : 'Продолжить бронирование',
                      ),
                      subtitle: Text(
                        '${attempt.propertyTitle} · ${attempt.room.name} · '
                        '${dateLabel(attempt.query.checkIn)} — ${dateLabel(attempt.query.checkOut)}',
                      ),
                      onTap: () => _resumeReservation(attempt),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            _SearchField(
              controller: _city,
              label: 'Город',
              textCapitalization: TextCapitalization.words,
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Укажите город'
                  : null,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _dateTile(context, 'Заезд', _dates.start)),
                const SizedBox(width: 12),
                Expanded(child: _dateTile(context, 'Выезд', _dates.end)),
              ],
            ),
            if (_invalidDates)
              Text(
                'Выберите дату выезда после даты заезда',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _SearchField(
                    controller: _guests,
                    label: 'Гости',
                    keyboardType: TextInputType.number,
                    validator: (value) =>
                        (int.tryParse(value?.trim() ?? '') ?? 0) < 1
                        ? 'Укажите число гостей'
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _SearchField(
                    controller: _budget,
                    label: 'Бюджет, USD',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) return null;
                      final budget = _maxTotal;
                      return budget == null || !budget.isFinite || budget < 0
                          ? 'Укажите сумму'
                          : null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text(
              'Условия для работы',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _SearchField(
                    controller: _wifi,
                    label: 'Wi-Fi от, Мбит/с',
                    color: catalogMint,
                    keyboardType: TextInputType.number,
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) return null;
                      final speed = _minWifi;
                      return speed == null || speed < 0
                          ? 'Укажите скорость'
                          : null;
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilterChip(
                    label: const Text('Рабочее место'),
                    backgroundColor: catalogMint,
                    selectedColor: catalogMint,
                    side: const BorderSide(color: catalogBorder),
                    selected: _needsWorkspace,
                    onSelected: (value) =>
                        setState(() => _needsWorkspace = value),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dateTile(BuildContext context, String label, DateTime date) {
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: _selectDates,
      style: OutlinedButton.styleFrom(
        alignment: AlignmentDirectional.centerStart,
        backgroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: catalogMuted),
          ),
          const SizedBox(height: 3),
          Text(
            shortDateLabel(date),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: catalogInk,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.label,
    required this.validator,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.color,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?) validator;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return CatalogPanel(
      color: color,
      padding: const EdgeInsets.fromLTRB(13, 9, 13, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(color: catalogMuted),
            ),
          ),
          const SizedBox(height: 3),
          Semantics(
            label: label,
            child: TextFormField(
              controller: controller,
              validator: validator,
              keyboardType: keyboardType,
              textCapitalization: textCapitalization,
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                isDense: true,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
