import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/theme/app_appearance.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/settings_dialog.dart';

void main() {
  test('dark theme uses a dark scheme and keeps the slide surface white', () {
    final dark = AppTheme.dark();
    expect(dark.brightness, Brightness.dark);
    expect(dark.colorScheme.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, isNot(Colors.white));
    expect(AppTheme.slideSurface, Colors.white);
    expect(AppTheme.slideInk, const Color(0xFF1F2A44));
    expect(AppTheme.light().brightness, Brightness.light);
  });

  test('appearance names map to theme modes and title bar brightness', () {
    expect(parseAppearanceMode(null), AppAppearanceMode.light);
    expect(parseAppearanceMode('system'), AppAppearanceMode.system);
    expect(parseAppearanceMode('dark'), AppAppearanceMode.dark);
    expect(themeModeOf(AppAppearanceMode.system), ThemeMode.system);
    expect(titleBarDark(AppAppearanceMode.dark, Brightness.light), isTrue);
    expect(titleBarDark(AppAppearanceMode.light, Brightness.dark), isFalse);
    expect(titleBarDark(AppAppearanceMode.system, Brightness.dark), isTrue);
  });

  test('appearance is stored apart from report settings', () async {
    final directory = await Directory.systemTemp.createTemp('appearance_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}${Platform.pathSeparator}appearance.txt');
    final appearance = AppAppearance(file: file);
    expect(appearance.mode, AppAppearanceMode.light);
    await appearance.use(AppAppearanceMode.dark);
    expect(await file.readAsString(), 'dark');

    final reloaded = AppAppearance(file: file);
    await reloaded.load();
    expect(reloaded.mode, AppAppearanceMode.dark);
    expect(reloaded.themeMode, ThemeMode.dark);
  });

  testWidgets('settings can switch the screen to dark', (tester) async {
    final file = AppAppearance.instance.storageFile;
    late final bool existed;
    String? previousText;
    final previous = AppAppearance.instance.mode;
    await tester.runAsync(() async {
      existed = await file.exists();
      previousText = existed ? await file.readAsString() : null;
      await AppAppearance.instance.use(AppAppearanceMode.light);
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await AppAppearance.instance.use(previous);
        if (previousText == null) {
          if (await file.exists()) await file.delete();
        } else {
          await file.writeAsString(previousText!);
        }
      });
    });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.light,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showReportSettingsDialog(context),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('画面の明るさ'), findsOneWidget);
    await tester.tap(find.text('ダーク'));
    await tester.pump();
    await tester.runAsync(() async {});
    expect(AppAppearance.instance.mode, AppAppearanceMode.dark);
  });
}
