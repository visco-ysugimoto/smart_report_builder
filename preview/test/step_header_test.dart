import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/step_header.dart';

LayoutResult _emptyLayout() => const LayoutResult(
  schemaVersion: 1,
  slideWidthPt: 720,
  slideHeightPt: 540,
  elements: [],
  violations: [],
  skippedElementIds: [],
  previewMode: 'content',
);

void main() {
  Widget buildHeader(AppState state) {
    final service = ReportService(state);
    return MaterialApp(
      locale: const Locale('ja'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: AppScope(
          state: state,
          service: service,
          child: const StepHeader(),
        ),
      ),
    );
  }

  Future<void> pumpAtDesktopSize(WidgetTester tester, AppState state) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(buildHeader(state));
  }

  testWidgets('renders all three step labels', (tester) async {
    final state = AppState();
    await pumpAtDesktopSize(tester, state);

    expect(find.text('案件'), findsOneWidget);
    expect(find.text('表紙・機器'), findsOneWidget);
    expect(find.text('カメラ'), findsOneWidget);
    expect(find.text('結果レイアウト'), findsOneWidget);
    expect(find.text('展開'), findsOneWidget);
  });

  testWidgets('hides save button until a project is open', (tester) async {
    final state = AppState();
    await pumpAtDesktopSize(tester, state);
    expect(find.byKey(const Key('header-save')), findsNothing);

    state.setProject(
      directory: '/tmp/demo',
      projectPath: '/tmp/demo/project.json',
      layoutPath: '/tmp/demo/layout.json',
      pptxPath: '/tmp/demo/report.pptx',
    );
    state.updateDocuments(
      layout: _emptyLayout(),
      projectJson: '{"slides":[{"id":"slide-1"}]}',
    );
    state.setStep(WorkflowStep.master);
    await tester.pump();

    expect(find.byKey(const Key('header-save')), findsOneWidget);
    expect(find.byKey(const Key('header-close-project')), findsOneWidget);
  });

  testWidgets('opens the saved defaults dialog', (tester) async {
    final state = AppState();
    await pumpAtDesktopSize(tester, state);
    await tester.tap(find.byKey(const Key('header-settings')));
    await tester.pumpAndSettle();

    expect(find.text('保存先とひな形の設定'), findsOneWidget);
    expect(find.text('ひな形フォルダ'), findsOneWidget);
    expect(find.text('評価レポート 横のテンプレート'), findsOneWidget);
    expect(find.text('評価レポート 縦のテンプレート'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('保存先とひな形の設定'), findsNothing);
  });

  testWidgets('shows an update badge near settings when the list differs', (
    tester,
  ) async {
    final state = AppState();
    await pumpAtDesktopSize(tester, state);
    expect(find.byKey(const Key('header-settings-update-badge')), findsNothing);

    state.setSvgListHasUpdates(true);
    await tester.pump();
    expect(find.byKey(const Key('header-settings-update-badge')), findsOneWidget);

    state.setSvgListHasUpdates(false);
    await tester.pump();
    expect(find.byKey(const Key('header-settings-update-badge')), findsNothing);
  });

  testWidgets('opens a finished step and leaves a later step closed', (
    tester,
  ) async {
    final state = AppState();
    state.reach(WorkflowStep.documents);
    await pumpAtDesktopSize(tester, state);

    await tester.tap(find.byKey(const Key('step-表紙・機器')));
    await tester.pump();
    expect(state.step, WorkflowStep.documents);

    await tester.tap(find.byKey(const Key('step-カメラ')));
    await tester.pump();
    expect(state.step, WorkflowStep.documents);
  });

  testWidgets('skip opens the next step without changing project data', (
    tester,
  ) async {
    final state = AppState();
    state.setProject(
      directory: '/tmp/demo',
      projectPath: '/tmp/demo/project.json',
      layoutPath: '/tmp/demo/layout.json',
      pptxPath: '/tmp/demo/report.pptx',
    );
    state.updateDocuments(
      layout: _emptyLayout(),
      projectJson: '{"slides":[{"id":"slide-1"}]}',
    );
    await pumpAtDesktopSize(tester, state);

    for (final expected in [
      WorkflowStep.documents,
      WorkflowStep.camera,
      WorkflowStep.master,
      WorkflowStep.expand,
    ]) {
      await tester.tap(find.byKey(const Key('header-skip')));
      await tester.pump();
      expect(state.step, expected);
      expect(state.canOpen(expected), isTrue);
    }
    expect(find.byKey(const Key('header-skip')), findsNothing);
    expect(state.projectPath, '/tmp/demo/project.json');
    expect(state.pptxPath, '/tmp/demo/report.pptx');
    expect(state.projectJson, '{"slides":[{"id":"slide-1"}]}');
    expect(state.reached, WorkflowStep.expand);
  });
}
