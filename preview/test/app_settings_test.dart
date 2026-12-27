import 'dart:io';
import 'dart:convert';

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

  test('moves a legacy workspace, managed images and undo with its case', () async {
    final root = await Directory.systemTemp.createTemp('portable-workspace');
    addTearDown(() => root.delete(recursive: true));
    final report = await Directory('${root.path}/case').create();
    final store = '${root.path}/store';
    final legacy = Directory(editorWorkspaceFor(report.path, storageRoot: store));
    final media = await Directory('${legacy.path}/assets').create(recursive: true);
    final image = await File('${media.path}/sample.png').writeAsBytes([1, 2, 3]);
    final payload = jsonEncode({
      'assets': [{'id': 'a', 'path': image.absolute.path}],
      'slide': {'title': 'saved', 'rois': [{'id': 'roi-1'}]},
    });
    await File('${legacy.path}/project.json').writeAsString(payload);
    await File('${legacy.path}/project.json.history.json').writeAsString(jsonEncode({
      'undo': [base64Encode(utf8.encode(payload))], 'redo': [],
    }));
    await resolveCaseWorkspace(report.path, storageRoot: store);
    final moved = await report.rename('${root.path}/moved');
    final reopened = await resolveCaseWorkspace(moved.path, storageRoot: '${root.path}/other-store');
    final doc = jsonDecode(await File('$reopened/project.json').readAsString());
    expect(doc['slide']['rois'].first['id'], 'roi-1');
    final relative = doc['assets'].first['path'];
    expect(relative, 'assets/sample.png');
    expect(await File('$reopened/$relative').readAsBytes(), [1, 2, 3]);
    final history = jsonDecode(await File('$reopened/project.json.history.json').readAsString());
    expect(jsonDecode(utf8.decode(base64Decode(history['undo'].first))), doc);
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

  test('flags corrupt workspace project without treating it as missing', () async {
    final root = await Directory.systemTemp.createTemp('workspace_corrupt_');
    addTearDown(() => root.delete(recursive: true));
    final workspace = Directory('${root.path}\\workspace');
    await workspace.create();
    await File('${workspace.path}\\project.json').writeAsString('{not json');

    expect(await isReadableWorkspaceProject(workspace.path), isFalse);
    expect(await readWorkspacePaper(workspace.path), isNull);
  });

  test('blank settings keep the built-in locations', () {
    const defaults = ReportDefaults();
    expect(defaults.caseRootOrDefault, defaultEvaluationRoot());
    expect(defaults.masterFolderOrNull, isNull);
    expect(defaults.templateFor('landscape'), isNull);
    expect(defaults.templateFor('portrait'), isNull);
    expect(defaults.templateFor('16x9'), isNull);
    expect(
      defaults.svgListSiteOrDefault,
      'https://viscotech.sharepoint.com/sites/ViSCOEvalutionReportTemplate',
    );
    expect(defaults.svgListIdOrDefault, 'e453bf9b-2ca0-4e73-b2f1-c222bb69f132');
    expect(defaults.svgListClientIdOrDefault, isEmpty);
    expect(defaults.svgListAuthModeOrDefault, svgAuthModeWebLogin);
    expect(isUsableSvgClientId(''), isFalse);
    expect(isUsableSvgClientId(retiredPnpClientId), isFalse);
    expect(
      isUsableSvgClientId('{11111111-2222-3333-4444-555555555555}'),
      isTrue,
    );
    expect(
      defaultSvgListSite,
      'https://viscotech.sharepoint.com/sites/ViSCOEvalutionReportTemplate',
    );
    expect(defaultSvgListId, 'e453bf9b-2ca0-4e73-b2f1-c222bb69f132');
    expect(defaultSvgListName, 'レポートテンプレート図形');
  });

  test('default evaluation root comes from this PC profile at runtime', () {
    final root = defaultEvaluationRoot();
    expect(root, contains('01_評価'));
    final profile = Platform.environment['USERPROFILE'];
    if (profile != null && profile.isNotEmpty) {
      expect(root, startsWith(profile));
      expect(
        root,
        endsWith(
          '${Platform.pathSeparator}Documents${Platform.pathSeparator}01_評価',
        ),
      );
    }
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

  test('failed persistence keeps previous settings and allows retry', () async {
    final directory = await Directory.systemTemp.createTemp('settings_retry');
    addTearDown(() => directory.delete(recursive: true));
    final parent = '${directory.path}/config';
    final blocked = File(parent);
    await blocked.writeAsString('occupied');
    final file = File('$parent/settings.json');
    final settings = AppSettings(file: file);
    const value = ReportDefaults(svgRoot: 'drawings');
    await expectLater(settings.save(value), throwsA(isA<FileSystemException>()));
    expect(settings.defaults.svgRoot, isEmpty);
    await blocked.delete();
    await settings.save(value);
    final reopened = AppSettings(file: file);
    await reopened.load();
    expect(reopened.defaults.svgRoot, 'drawings');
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