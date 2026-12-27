import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/optical_layout.dart';
import 'package:smart_report_preview/roi_persist.dart' show reportSession;
import 'package:smart_report_preview/screens/camera_layout_screen.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';

void main() {
  test(
    'opening publishes the completed project and reports failures',
    () async {
      final root = await Directory.systemTemp.createTemp('next-transition-');
      final state = AppState();
      final service = ReportService(state);
      final project = File('${root.path}${Platform.pathSeparator}project.json');
      final metadata = File(
        '${root.path}${Platform.pathSeparator}evaluation_dir.txt',
      );
      try {
        final python = File(
          '${Directory.current.parent.path}${Platform.pathSeparator}.venv'
          '${Platform.pathSeparator}Scripts${Platform.pathSeparator}python.exe',
        );
        final created = await Process.run(
          python.existsSync() ? python.path : 'python',
          [
            '-c',
            'import sys; from smart_report_builder.project_factory import create_report; '
                'from smart_report_builder.project_store import save_project; '
                'save_project(create_report(), sys.argv[1])',
            project.path,
          ],
          environment: {
            'PYTHONPATH':
                '${Directory.current.parent.path}${Platform.pathSeparator}src',
          },
        );
        expect(created.exitCode, 0, reason: '${created.stderr}');
        await metadata.writeAsString(root.path);
        final original = await project.readAsString();

        final notifications = <String>[];
        state.addListener(() {
          notifications.add(
            '${state.step.name}|${state.busy}|${state.hasOpenProject}',
          );
        });
        await service.openProject(project.path);
        expect(state.busy, isFalse);
        expect(state.step, WorkflowStep.master);
        expect(state.hasOpenProject, isTrue);
        expect(state.evaluationDirectory, root.path);
        expect(notifications, ['start|true|false', 'master|false|true']);
        expect(await project.readAsString(), original);

        await service.save();
        expect(state.errorMessage, isNull);

        // 保存先を書き込めない状態にしても、未保存の編集とエラーを保持する。
        final frame = state.result!.elements.firstWhere(
          (e) => e.kind == 'image_frame',
        );
        await service.setHeading(frameId: frame.elementId, text: '保存前の編集');
        expect(reportSession.dirty, isTrue);
        final saved = await project.readAsString();
        // 保存処理は project.json の置き換えに失敗すると編集を残す。
        await project.delete();
        await Directory(project.path).create();
        await service.save();
        expect(state.errorMessage, isNotNull);
        expect(state.busy, isFalse);
        expect(reportSession.dirty, isTrue);
        expect(state.projectJson, contains('保存前の編集'));
        await Directory(project.path).delete();
        await project.writeAsString(saved);

        state.closeProject();
        await metadata.writeAsBytes([0xff, 0xfe, 0xff]);
        notifications.clear();
        await expectLater(service.openProject(project.path), throwsA(anything));
        expect(state.busy, isFalse);
        expect(state.errorMessage, isNotNull);
        expect(state.step, WorkflowStep.start);
        // メタデータの読み込みに失敗した場合、配置データを反映する前にエラーを通知する。
        expect(notifications.last, 'start|false|false');

        state.closeProject();
        await project.writeAsString('{invalid');
        await expectLater(service.openProject(project.path), throwsA(anything));
        expect(state.busy, isFalse);
        expect(state.errorMessage, isNotNull);
        expect(state.step, WorkflowStep.start);
      } finally {
        reportSession.close();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        try {
          await root.delete(recursive: true);
        } on FileSystemException {
          // Windows では終了中のプロセスが一時的にファイルを保持することがある。
        }
      }
    },
    skip: !Platform.isWindows,
  );

  testWidgets('navigation changes preserve camera input and save errors', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('camera-next-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));

    final spec = OpticalSpec(
      stages: [
        OpticalStage(name: 'ST1'),
        OpticalStage(name: 'ST2'),
      ],
      cameras: [
        OpticalCamera(
          id: 'C1',
          stage: 'ST1',
          cameraModel: 'Model',
          lensModel: 'Lens',
        ),
        OpticalCamera(
          id: 'C2',
          stage: 'ST2',
          cameraModel: 'Second model',
          lensModel: 'Lens',
        ),
      ],
      lights: [],
    );
    var continuing = false;
    var locale = const Locale('ja');
    var nextCount = 0;
    late StateSetter update;

    Future<OpticalCommandResult> run(List<String> args) async {
      return const OpticalCommandResult(
        0,
        '{"cameras":[],"lights":[],"notes":[]}',
        '',
      );
    }

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CameraLayoutScreen(
              reportDirectory: root.path,
              reportPath: '${root.path}${Platform.pathSeparator}report.pptx',
              xlsmPath: '${root.path}${Platform.pathSeparator}list.xlsm',
              svgRoot: root.path,
              pythonExecutable: 'python',
              run: run,
              initialSpec: spec,
              canContinue: true,
              continuing: continuing,
              onContinue: () async {
                nextCount++;
              },
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    Finder tilt(String label) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    );
    AppLocalizations l10n() =>
        AppLocalizations.of(tester.element(find.byType(CameraLayoutScreen)));
    Widget form() => tester
        .widgetList<AbsorbPointer>(find.byType(AbsorbPointer))
        .firstWhere((w) => w.child is SingleChildScrollView);

    final initialForm = form();
    update(() => continuing = true);
    await tester.pump();
    expect(identical(form(), initialForm), isTrue);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('layout-next')))
          .onPressed,
      isNull,
    );
    update(() => continuing = false);
    await tester.pump();
    await tester.tap(find.byKey(const Key('layout-next')));
    expect(nextCount, 1);

    final field = tilt(l10n().layoutTilt);
    await tester.ensureVisible(field);
    await tester.enterText(field, 'invalid');
    await tester.pump();
    expect(tester.widget<TextField>(field).decoration!.errorText, isNotNull);
    update(() => continuing = true);
    await tester.pump();
    expect(tester.widget<TextField>(field).controller!.text, 'invalid');
    expect(tester.widget<TextField>(field).decoration!.errorText, isNotNull);
    update(() => continuing = false);
    await tester.pump();

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        if (condition()) {
          await tester.pump();
          return;
        }
      }
      fail('condition not met');
    }

    final saved = File(opticalLayoutSpecPath(root.path));
    await tester.enterText(field, '8');
    await waitFor(() {
      if (!saved.existsSync()) return false;
      try {
        final data = jsonDecode(saved.readAsStringSync()) as Map;
        return (data['cameras'] as List).first['tilt_deg'] == 8;
      } on FileSystemException {
        return false;
      }
    });
    expect(tester.widget<TextField>(field).decoration!.errorText, isNull);

    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await saved.parent.delete(recursive: true);
      await File(saved.parent.path).writeAsString('blocked');
    });
    await tester.enterText(field, '9');
    await waitFor(
      () => find.textContaining('PathExistsException').evaluate().isNotEmpty,
    );
    update(() => continuing = true);
    await tester.pump();
    expect(find.textContaining('PathExistsException'), findsWidgets);
    expect(tester.widget<TextField>(field).controller!.text, '9');
    update(() => continuing = false);
    await tester.pump();

    update(() => locale = const Locale('en'));
    await tester.pumpAndSettle();
    expect(tilt(l10n().layoutTilt), findsOneWidget);

    await tester.runAsync(() async {
      await File(saved.parent.path).delete();
      await saved.parent.create(recursive: true);
    });
    await tester.tap(find.byKey(const Key('layout-stage-ST2')));
    await waitFor(() => find.textContaining('Second model').evaluate().isNotEmpty);
    expect(find.textContaining('Second model'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 200));
  });
}
