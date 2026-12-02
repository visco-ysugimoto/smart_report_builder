import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/layout_preset_bar.dart';

void main() {
  testWidgets('shows every layout preset without clipping at a narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState()
      ..updateDocuments(
        layout: const LayoutResult(
          schemaVersion: 1,
          slideWidthPt: 720,
          slideHeightPt: 540,
          elements: [],
          violations: [],
          skippedElementIds: [],
          previewMode: 'content',
        ),
      )
      ..setPreset('horizontal-2');
    final service = ReportService(state);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AppScope(
            state: state,
            service: service,
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: LayoutPresetBar(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    for (final key in const [
      'preset:horizontal-1',
      'preset:horizontal-4',
      'preset:grid-3x3',
      'preset:overall-zoom',
    ]) {
      final chip = find.byKey(Key(key));
      expect(chip, findsOneWidget);
      final box = tester.getRect(chip);
      expect(box.width, greaterThan(0));
      expect(box.height, greaterThan(0));
      expect(box.bottom, lessThanOrEqualTo(720));
    }
  });
}
