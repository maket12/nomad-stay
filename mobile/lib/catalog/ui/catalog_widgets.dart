import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';

const catalogGreen = Color(0xFF1E5145);
const catalogMint = Color(0xFFD7ECE2);
const catalogSurface = Color(0xFFF0F4EF);
const catalogBorder = Color(0xFFD0DED5);
const catalogInk = Color(0xFF152D28);
const catalogMuted = Color(0xFF46635B);

class CatalogBody extends StatelessWidget {
  const CatalogBody({super.key, required this.children, this.footer});

  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final footerInScroll =
            constraints.maxHeight < 400 ||
            MediaQuery.viewInsetsOf(context).bottom > 0;
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: _CatalogWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...children,
                      if (footerInScroll && footer != null) ...[
                        const SizedBox(height: 18),
                        footer!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
            if (!footerInScroll && footer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                child: _CatalogWidth(child: footer!),
              ),
          ],
        );
      },
    ),
  );
}

class _CatalogWidth extends StatelessWidget {
  const _CatalogWidth({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class CatalogPanel extends StatelessWidget {
  const CatalogPanel({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color ?? Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: color == null ? Border.all(color: catalogBorder) : null,
    ),
    child: child,
  );
}

class CatalogTag extends StatelessWidget {
  const CatalogTag(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: catalogMint,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: catalogGreen),
      ),
    ),
  );
}

class CatalogNotice extends StatelessWidget {
  const CatalogNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => CatalogBody(
    children: [
      const SizedBox(height: 48),
      Icon(icon, size: 40, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: 16),
      Text(
        title,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 8),
      Text(message, textAlign: TextAlign.center),
      Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Center(
          child: OutlinedButton(onPressed: onAction, child: Text(action)),
        ),
      ),
    ],
  );
}

String catalogError(Object? error) => error is CatalogException
    ? error.message
    : 'Не удалось прочитать данные каталога. Попробуйте ещё раз';

String amountLabel(num amount, String currency) {
  final digits = amount % 1 == 0 ? 0 : 2;
  final number = amount.toStringAsFixed(digits).replaceAll('.', ',');
  return '$number $currency';
}

String dateLabel(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '$day.$month.${date.year}';
}

const _months = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

const _shortMonths = [
  'янв',
  'фев',
  'мар',
  'апр',
  'май',
  'июн',
  'июл',
  'авг',
  'сен',
  'окт',
  'ноя',
  'дек',
];

String shortDateLabel(DateTime date) =>
    '${date.day} ${_shortMonths[date.month - 1]} ${date.year}';

int stayNights(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

String stayDateLabel(DateTime start, DateTime end) {
  if (start.year != end.year) {
    return '${shortDateLabel(start)} — ${shortDateLabel(end)}';
  }
  if (start.month != end.month) {
    return '${start.day} ${_months[start.month - 1]} — '
        '${end.day} ${_months[end.month - 1]} ${end.year}';
  }
  return '${start.day}–${end.day} ${_months[end.month - 1]} ${end.year}';
}

String guestCountLabel(int count) =>
    _quantity(count, 'гость', 'гостя', 'гостей');

String nightCountLabel(int count) => _quantity(count, 'ночь', 'ночи', 'ночей');

String _quantity(int count, String one, String few, String many) {
  final lastTwo = count % 100;
  final last = count % 10;
  if (lastTwo >= 11 && lastTwo <= 14) return '$count $many';
  if (last == 1) return '$count $one';
  if (last >= 2 && last <= 4) return '$count $few';
  return '$count $many';
}

String cityLabel(String city) => city == 'Ho Chi Minh City' ? 'Хошимин' : city;

String propertyTypeLabel(String type) => switch (type) {
  'apartment' => 'Апартаменты',
  'hotel' => 'Отель',
  'coliving' => 'Коливинг',
  _ => 'Жильё',
};

String wifiLabel(int? speed) =>
    speed == null ? 'Нет данных о Wi-Fi' : '$speed Мбит/с';

String workspaceLabel(bool? available) => switch (available) {
  true => 'Есть рабочее место',
  false => 'Рабочего места нет',
  null => 'Нет данных о рабочем месте',
};
