import 'package:material_ui/material_ui.dart';

import '../catalog_api.dart';

class CatalogBody extends StatelessWidget {
  const CatalogBody({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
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
