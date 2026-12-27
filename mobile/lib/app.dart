import 'package:material_ui/material_ui.dart';

import 'catalog/catalog_api.dart';
import 'catalog/ui/catalog_widgets.dart';
import 'catalog/ui/search_page.dart';

class NomadStayApp extends StatelessWidget {
  const NomadStayApp({super.key, required this.api});

  final CatalogApi api;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: catalogGreen).copyWith(
      primary: catalogGreen,
      onPrimary: Colors.white,
      primaryContainer: catalogMint,
      onPrimaryContainer: catalogGreen,
      surface: catalogSurface,
      onSurface: catalogInk,
      onSurfaceVariant: catalogMuted,
      outline: catalogBorder,
      outlineVariant: catalogBorder,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: catalogBorder),
    );
    return MaterialApp(
      title: 'NomadStay',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        overscroll: false,
        physics: const ClampingScrollPhysics(),
      ),
      theme: ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: catalogSurface,
        appBarTheme: const AppBarTheme(
          backgroundColor: catalogSurface,
          foregroundColor: catalogGreen,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          shape: Border(bottom: BorderSide(color: catalogBorder)),
          titleTextStyle: TextStyle(
            color: catalogInk,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        dividerTheme: const DividerThemeData(color: catalogBorder),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: shape.copyWith(side: const BorderSide(color: catalogBorder)),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            shape: shape,
            minimumSize: const Size(0, 52),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            shape: shape,
            backgroundColor: const Color(0xFFE7F0EA),
            side: const BorderSide(color: catalogBorder),
            minimumSize: const Size(0, 50),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 14,
          ),
          border: fieldBorder,
          enabledBorder: fieldBorder,
          focusedBorder: fieldBorder.copyWith(
            borderSide: const BorderSide(color: catalogGreen, width: 2),
          ),
        ),
      ),
      home: SearchPage(api: api),
    );
  }
}
