import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';

void main() {
  test('keeps the layout workspace outside the evaluation folder', () {
    const report = r'C:\Users\me\Documents\01_評価\084316_会社_案件\評価';
    final workspace = editorWorkspaceFor(report, storageRoot: r'D:\store');
    expect(workspace.startsWith(report), isFalse);
    expect(workspace, startsWith(r'D:\store\workspaces\'));
    expect(
      editorWorkspaceFor('$report\\', storageRoot: r'D:\store'),
      workspace,
    );
    expect(
      editorWorkspaceFor(r'C:\other\評価', storageRoot: r'D:\store'),
      isNot(workspace),
    );
  });

  test('remembers the evaluation folder for pptx export', () async {
    final root = await Directory.systemTemp.createTemp('export_dir_');
    addTearDown(() => root.delete(recursive: true));
    final evaluation = Directory('${root.path}\\評価');
    await evaluation.create();
    final workspace = '${root.path}\\workspace';

    await rememberEvaluationDirectory(
      workspace: workspace,
      evaluationDirectory: evaluation.path,
    );
    final report = File('${evaluation.path}\\report.pptx');
    await report.writeAsString('pptx');
    await rememberEvaluationReport(workspace: workspace, reportPath: report.path);
    expect(await readEvaluationDirectory(workspace), evaluation.path);
    expect(await readEvaluationReport(workspace), report.path);

    await evaluation.delete(recursive: true);
    expect(await readEvaluationDirectory(workspace), isNull);
    expect(await readEvaluationReport(workspace), isNull);
  });

  test('clears a leftover editor workspace for a recreated case folder', () async {
    final root = await Directory.systemTemp.createTemp('workspace_clear_');
    addTearDown(() => root.delete(recursive: true));
    final report = Directory('${root.path}\\評価');
    await report.create();
    final store = '${root.path}\\store';
    final workspacePath = editorWorkspaceFor(
      report.path,
      storageRoot: store,
    );
    final workspace = Directory(workspacePath);
    await workspace.create(recursive: true);
    await File('${workspace.path}\\project.json').writeAsString(
      '{"designMaster":{"orientation":"portrait"}}',
    );

    expect(await readWorkspacePaper(workspacePath), 'portrait');
    await clearEditorWorkspace(report.path, storageRoot: store);
    expect(await workspace.exists(), isFalse);
    expect(await readWorkspacePaper(workspacePath), isNull);
  });

  test('reads the paper orientation from the workspace project', () async {
    final root = await Directory.systemTemp.createTemp('workspace_paper_');
    addTearDown(() => root.delete(recursive: true));
    final workspace = Directory('${root.path}\\workspace');
    await workspace.create();
    await File('${workspace.path}\\project.json').writeAsString(
      '{"designMaster":{"orientation":"landscape"}}',
    );
    expect(await readWorkspacePaper(workspace.path), 'landscape');
    expect(await readWorkspacePaper('${root.path}\\missing'), isNull);
  });

  test('blank settings keep the built-in locations', () {
    const defaults = ReportDefaults();
    expect(defaults.caseRootOrDefault, defaultEvaluationRoot());
    expect(defaults.masterFolderOrNull, isNull);
    expect(defaults.templateFor('landscape'), isNull);
    expect(defaults.templateFor('portrait'), isNull);
    expect(defaults.templateFor('16x9'), isNull);
  });

  test('saves only the paths that were changed', () async {
    final directory = await Directory.systemTemp.createTemp('settings_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}\\settings.json');
    final settings = AppSettings(file: file);

    await settings.save(
      const ReportDefaults(
        caseRoot: r'C:\eval',
        landscapePptx: r'C:\landscape.pptx',
      ),
    );
    final reloaded = AppSettings(file: file);
    await reloaded.load();

    expect(reloaded.defaults.caseRootOrDefault, r'C:\eval');
    expect(reloaded.defaults.templateFor('landscape'), r'C:\landscape.pptx');
    expect(reloaded.defaults.templateFor('portrait'), isNull);
    expect(reloaded.defaults.masterFolderOrNull, isNull);
    expect(reloaded.defaults.svgRoot, isEmpty);
    expect(file.readAsStringSync(), isNot(contains('portraitPptx')));
    expect(file.readAsStringSync(), isNot(contains('svgRoot')));
  });

  test('remembers the part drawing folder', () async {
    final directory = await Directory.systemTemp.createTemp('settings_svg_');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}\\settings.json');
    final settings = AppSettings(file: file);
    await settings.save(const ReportDefaults(svgRoot: r'C:\svg_cache'));
    final reloaded = AppSettings(file: file);
    await reloaded.load();
    expect(reloaded.defaults.svgRootOrNull, r'C:\svg_cache');
  });
}