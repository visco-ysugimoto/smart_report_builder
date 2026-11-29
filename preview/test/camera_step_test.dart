import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/screens/camera_step_screen.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';

void main() {
  testWidgets('does not read the equipment list before the camera tab', (
    tester,
  ) async {
    final state = AppState();
    final request = EvaluationRequest(
      projectNo: '84316',
      projectName: '端子高さ検査',
      accountName: '北辰テクノロジーズ株式会社',
      contactName: '森田',
      sourceText: '案件No',
    );
    state.setEvaluationCase(
      EvaluationCase(
        request: request,
        caseDirectory: r'C:\missing\case',
        reportDirectory: r'C:\missing\case\評価',
        alreadyExisted: false,
        reportName: 'report',
      ),
    );
    state.reach(WorkflowStep.documents);
    state.setStep(WorkflowStep.documents);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppScope(
          state: state,
          service: ReportService(state),
          child: const CameraStepScreen(),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('機器リストから配置を読み込んでいます'), findsNothing);
    expect(find.text('再読み込み'), findsNothing);
  });
}
