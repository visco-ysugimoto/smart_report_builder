import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/screens/master_slide_screen.dart';

void main() {
  testWidgets('master canvas has usable area at 1280x720', (tester) async {
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final message = details.exceptionAsString();
      if (message.contains('overflowed')) return;
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);
    tester.view.physicalSize = const Size(1280, 720);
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
      ..setStep(WorkflowStep.master);
    final service = ReportService(state);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppScope(
          state: state,
          service: service,
          child: const Scaffold(body: MasterSlideScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final canvasBox = tester.getRect(find.byKey(const Key('master-canvas')));
    expect(canvasBox.width, greaterThan(520));
    expect(canvasBox.height, greaterThan(360));
  });
}