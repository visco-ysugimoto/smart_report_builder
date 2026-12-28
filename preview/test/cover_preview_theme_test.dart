import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/cover_form_panel.dart';

void main() {
  const requestText = '''
案件No（Deal #）：84316
・正式案件名（Proper Project Name）：端子高さ検査
・正式取引先名（Proper Account Name）：北辰テクノロジー株式会社
・正式取引担当者名（Proper Contact Name）：森田様
アイテム名(Item Name)  ：基板用コネクタ
ワークサイズ(Work Size)：125 × 45 × 18 mm
検査内容(Inspection contents)：02:寸法検査
''';

  Future<void> pumpCover(WidgetTester tester, ThemeMode mode) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final request = parseEvaluationRequest(requestText)!;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: mode,
        home: Scaffold(
          body: CoverFormPanel(
            request: request,
            reportName: request.reportNameFor(DateTime(2026, 11, 25)),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Color? textColor(WidgetTester tester, String text) {
    return tester.widget<Text>(find.text(text).first).style?.color;
  }

  Color previewSurface(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find.ancestor(
        of: find.text('評価レポート'),
        matching: find.byType(DecoratedBox),
      ).first,
    );
    return (box.decoration as BoxDecoration).color!;
  }

  testWidgets('light cover preview stays white with dark text', (tester) async {
    await pumpCover(tester, ThemeMode.light);
    expect(previewSurface(tester), AppTheme.slideSurface);
    expect(textColor(tester, '（未記入）'), AppTheme.slideInk);
    expect(textColor(tester, '（見解は未記入）'), AppTheme.slideInk);
    expect(textColor(tester, '評価レポート'), AppTheme.slideInk);
  });

  testWidgets('dark cover preview uses a dark surface and light text', (
    tester,
  ) async {
    await pumpCover(tester, ThemeMode.dark);
    final surface = previewSurface(tester);
    final ink = textColor(tester, '（未記入）');
    expect(surface, isNot(AppTheme.slideSurface));
    expect(surface.computeLuminance(), lessThan(0.2));
    expect(ink, isNot(AppTheme.slideInk));
    expect(ink!.computeLuminance(), greaterThan(0.6));
    expect(textColor(tester, '（見解は未記入）'), ink);
    expect(textColor(tester, '評価レポート'), ink);
    expect(
      tester.widget<Text>(find.textContaining('取引先：').first).style?.color,
      ink,
    );
  });
}
