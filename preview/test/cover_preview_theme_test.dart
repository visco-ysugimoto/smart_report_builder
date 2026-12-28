import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  testWidgets('dark cover preview keeps placeholder text as dark as light mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final request = parseEvaluationRequest(requestText)!;
    final previewKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: RepaintBoundary(
            key: previewKey,
            child: CoverFormPanel(
              request: request,
              reportName: request.reportNameFor(DateTime(2026, 11, 25)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    Color? colorOf(String text) {
      final widget = tester.widget<Text>(find.text(text).first);
      return widget.style?.color ??
          DefaultTextStyle.of(tester.element(find.text(text).first)).style.color;
    }

    expect(colorOf('（未記入）'), AppTheme.slideInk);
    expect(colorOf('（見解は未記入）'), AppTheme.slideInk);
    expect(colorOf('評価レポート'), AppTheme.slideInk);
    expect(
      tester.widget<Text>(find.textContaining('取引先：').first).style?.color,
      AppTheme.slideInk,
    );

    final destination = Platform.environment['COVER_PREVIEW_PNG'];
    if (destination != null && destination.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary =
            previewKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File(destination);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
      });
    }
  });
}
