import 'package:baraka_funds/config/theme.dart';
import 'package:baraka_funds/providers/auth_provider.dart';
import 'package:baraka_funds/providers/configuration_provider.dart';
import 'package:baraka_funds/providers/home_summary_provider.dart';
import 'package:baraka_funds/providers/zakat_provider.dart';
import 'package:baraka_funds/screens/login_screen.dart';
import 'package:baraka_funds/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('typed User ID and password are dark on the light fields ($mode)',
        (t) async {
      SharedPreferences.setMockInitialValues({});
      await StorageService.init();
      t.view.physicalSize = const Size(390, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => ZakatProvider()),
          ChangeNotifierProvider(create: (_) => ConfigurationProvider()),
          ChangeNotifierProvider(create: (_) => HomeSummaryProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          home: const LoginScreen(),
        ),
      ));
      await t.pump(const Duration(seconds: 1));
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        await t.enterText(fields.at(i), 'secret$i');
        final style = t.widget<TextField>(fields.at(i)).style!;
        // Dark text on the #F8FBF9 fill: readable whatever the theme is.
        expect(style.color!.computeLuminance(), lessThan(0.2));
      }
    });
  }
}
