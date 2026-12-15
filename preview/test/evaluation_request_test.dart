import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/evaluation_request.dart';

const _example = '''
案件No（Deal #）：84316
案件名（Opportunity Name）：24QX設備改造　別製品転用（端子高さ検査追加）
・正式案件名（Proper Project Name）：端子高さ検査
・正式取引先名（Proper Account Name）：北辰テクノロジー株式会社
・正式取引担当者名（Proper Contact Name）：森田様
''';

const _spaced = '''
案件No(Deal #)                              ：56849
案件名(Opportunity Name)                    ：別の案件名
・正式案件名(Proper Project Name)      ：ランプソケット外観検査システム2号機
・正式取引先名(Proper Account Name)    ：ティージーオプシード株式会社
・正式取引担当者名(Proper Contact Name)：粂田 様
''';

void main() {
  test('reads the cover names, not the opportunity name', () {
    final request = parseEvaluationRequest(_example);
    expect(request, isNotNull);
    expect(request!.projectNo, '84316');
    expect(request.projectName, '端子高さ検査');
    expect(request.accountName, '北辰テクノロジー株式会社');
    expect(request.contactName, '森田');
    expect(request.contactWithHonorific, '森田様');
    expect(request.folderName, '084316_北辰テクノロジー株式会社_端子高さ検査');
    expect(
      request.reportNameFor(DateTime(2027, 11, 4)),
      '084316_271104_T01_北辰テクノロジー株式会社_森田様_端子高さ検査_01',
    );
  });

  test('keeps the space before 様 in the report name', () {
    final request = parseEvaluationRequest(_spaced);
    expect(request, isNotNull);
    expect(request!.projectNo, '56849');
    expect(request.projectName, 'ランプソケット外観検査システム2号機');
    expect(request.contactName, '粂田 ');
    expect(
      request.folderName,
      '056849_ティージーオプシード株式会社_ランプソケット外観検査システム2号機',
    );
    expect(
      request.reportNameFor(DateTime(2026, 1, 22)),
      '056849_260122_T01_ティージーオプシード株式会社_粂田 様_ランプソケット外観検査システム2号機_01',
    );
  });

  test('reads the product fields used on the cover', () {
    final request = parseEvaluationRequest('''
$_example
アイテム名(Item Name)  ：基板用コネクタ
ワークサイズ(Work Size)：125 × 45 × 18 mm
検査内容(Inspection contents)           ：02:寸法検査
''');
    expect(request, isNotNull);
    expect(request!.itemName, '基板用コネクタ');
    expect(request.workSize, '125 × 45 × 18 mm');
    expect(request.inspection, '02:寸法検査');
    expect(request.reportNameFor(DateTime(2027, 11, 4)).contains('_T01_'), isTrue);
    expect(
      editionFromReportName(request.reportNameFor(DateTime(2027, 11, 4))),
      '1',
    );
    expect(editionFromReportName('084316_271104_T03_会社_担当様_案件_01'), '3');
    expect(editionFromReportName('084316_271104_T10_会社_担当様_案件_01'), '0');
    expect(editionFromReportName('名前だけ'), '1');
    expect(formatCoverDate(DateTime(2026, 1, 2)), '2026/01/02');
  });

  test('rejects text that has no deal number', () {
    expect(parseEvaluationRequest('正式案件名：端子高さ検査'), isNull);
  });

  test('replaces characters that cannot be used in a folder name', () {
    final request = parseEvaluationRequest('''
案件No：12/3
正式案件名：高さ:検査
正式取引先名：北辰<本社>
正式取引担当者名：森田様
''');
    expect(request!.folderName, '012_3_北辰_本社__高さ_検査');
  });

  test('copies the template and writes the request as UTF-16', () async {
    final root = await Directory.systemTemp.createTemp('eval_case_');
    addTearDown(() => root.delete(recursive: true));
    final template = Directory('${root.path}\\●新規フォルダ　コピーしてお使いください');
    await Directory('${template.path}\\評価\\撮像画像').create(recursive: true);
    await File('${template.path}\\評価\\機器リスト.csv').writeAsString('id');
    await Directory('${template.path}\\客先資料').create(recursive: true);

    final request = parseEvaluationRequest(_example)!;
    final created = await createEvaluationCase(
      request: request,
      rootPath: root.path,
      now: DateTime(2027, 11, 4),
    );

    expect(created.alreadyExisted, isFalse);
    expect(created.caseDirectory, endsWith(request.folderName));
    expect(created.reportDirectory, endsWith('\\評価'));
    expect(created.reportName, request.reportNameFor(DateTime(2027, 11, 4)));
    expect(
      File('${created.reportDirectory}\\機器リスト.csv').existsSync(),
      isTrue,
    );
    expect(Directory('${created.reportDirectory}\\撮像画像').existsSync(), isTrue);
    expect(Directory('${created.caseDirectory}\\客先資料').existsSync(), isTrue);

    final bytes = await File('${created.caseDirectory}\\評価依頼書.txt').readAsBytes();
    expect(_decodeUtf16Le(bytes), startsWith('案件No（Deal #）：84316'));

    final again = await createEvaluationCase(
      request: request,
      rootPath: root.path,
      now: DateTime(2027, 11, 5),
    );
    expect(again.alreadyExisted, isTrue);
    expect(again.caseDirectory, created.caseDirectory);
    expect(again.reportName, isNull);
    expect(
      Directory(root.path).listSync().whereType<Directory>().length,
      2,
    );
  });

  test('copies the master folder named in settings', () async {
    final root = await Directory.systemTemp.createTemp('eval_master_');
    addTearDown(() => root.delete(recursive: true));
    final master = Directory('${root.path}\\ひな形');
    await Directory('${master.path}\\評価').create(recursive: true);
    await File('${master.path}\\評価\\note.txt').writeAsString('ok');
    final request = parseEvaluationRequest(_example)!;

    final created = await createEvaluationCase(
      request: request,
      rootPath: root.path,
      masterFolder: master.path,
      now: DateTime(2027, 11, 4),
    );

    expect(
      File('${created.reportDirectory}\\note.txt').readAsStringSync(),
      'ok',
    );
  });

  test('stops when the template folder is missing', () async {
    final root = await Directory.systemTemp.createTemp('eval_missing_');
    addTearDown(() => root.delete(recursive: true));
    final request = parseEvaluationRequest(_example)!;
    expect(
      createEvaluationCase(request: request, rootPath: root.path),
      throwsA(
        isA<EvaluationFolderException>().having(
          (error) => error.failure,
          'failure',
          EvaluationFolderFailure.templateMissing,
        ),
      ),
    );
  });

  test('finds the renamed equipment workbook first', () async {
    final directory = await Directory.systemTemp.createTemp('xlsm_find_');
    addTearDown(() => directory.delete(recursive: true));
    await File('${directory.path}\\機器リスト_v69_admin.xlsm').writeAsString('old');
    await File('${directory.path}\\機器リスト_084316_report.xlsm').writeAsString('new');

    expect(
      await findEquipmentXlsm(
        reportDirectory: directory.path,
        reportName: '084316_report',
      ),
      '${directory.path}\\機器リスト_084316_report.xlsm',
    );
  });

  test('keeps the existing case when the replacement template is missing', () async {
    final root = await Directory.systemTemp.createTemp('eval_keep_');
    addTearDown(() => root.delete(recursive: true));
    final request = parseEvaluationRequest(_example)!;
    final prior = await Directory('${root.path}/${request.folderName}').create();
    final marker = await File('${prior.path}/marker.txt').writeAsString('original');
    await expectLater(
      createEvaluationCase(
        request: request, rootPath: root.path,
        masterFolder: '${root.path}/missing', overwrite: true,
      ),
      throwsA(isA<EvaluationFolderException>()),
    );
    expect(await marker.readAsString(), 'original');
  });

  test('overwrites an existing case folder when asked', () async {
    final root = await Directory.systemTemp.createTemp('eval_overwrite_');
    addTearDown(() => root.delete(recursive: true));
    final template = Directory('${root.path}\\●新規フォルダ　コピーしてお使いください');
    await Directory('${template.path}\\評価').create(recursive: true);
    await File('${template.path}\\評価\\機器リスト.csv').writeAsString('id');
    final request = parseEvaluationRequest(_example)!;
    final first = await createEvaluationCase(
      request: request,
      rootPath: root.path,
      now: DateTime(2027, 11, 4),
    );
    await File('${first.reportDirectory}\\marker.txt').writeAsString('old');

    final overwritten = await createEvaluationCase(
      request: request,
      rootPath: root.path,
      now: DateTime(2027, 11, 5),
      overwrite: true,
    );

    expect(overwritten.alreadyExisted, isFalse);
    expect(overwritten.caseDirectory, first.caseDirectory);
    expect(File('${overwritten.reportDirectory}\\marker.txt').existsSync(), isFalse);
    expect(File('${overwritten.reportDirectory}\\機器リスト.csv').existsSync(), isTrue);
    expect(
      overwritten.reportName,
      request.reportNameFor(DateTime(2027, 11, 5)),
    );
    expect(_stagingDirs(root), isEmpty);
  });

  test('removes leftover .srb-case staging without previous on the next create', () async {
    final root = await Directory.systemTemp.createTemp('eval_orphan_');
    addTearDown(() => root.delete(recursive: true));
    final template = Directory('${root.path}\\●新規フォルダ　コピーしてお使いください');
    await Directory('${template.path}\\評価').create(recursive: true);
    final orphan = await Directory('${root.path}\\.srb-case-leftover').create();
    await Directory('${orphan.path}\\new').create();
    await File('${orphan.path}\\new\\scratch.txt').writeAsString('temp');

    final cleaned = await cleanupOrphanCaseStaging(root);
    expect(cleaned, 1);
    expect(orphan.existsSync(), isFalse);

    final request = parseEvaluationRequest(_example)!;
    await createEvaluationCase(
      request: request,
      rootPath: root.path,
      now: DateTime(2027, 11, 4),
    );
    expect(_stagingDirs(root), isEmpty);
  });

  test('restores previous when create stops after backup rename', () async {
    final root = await Directory.systemTemp.createTemp('eval_midstop_');
    addTearDown(() => root.delete(recursive: true));
    final request = parseEvaluationRequest(_example)!;
    final caseDir = Directory('${root.path}\\${request.folderName}');
    // 上書き途中停止: 旧案件は staging/previous にだけあり、案件フォルダは無い。
    final staging = await Directory('${root.path}\\.srb-case-interrupted').create();
    await File('${staging.path}\\target.json').writeAsString(
      jsonEncode({
        'folderName': request.folderName,
        'projectNo': request.projectNo,
      }),
    );
    final previous = await Directory('${staging.path}\\previous').create();
    await File('${previous.path}\\唯一の旧データ.txt').writeAsString('keep-me');

    final cleaned = await cleanupOrphanCaseStaging(root);
    expect(cleaned, 1);
    expect(staging.existsSync(), isFalse);
    expect(caseDir.existsSync(), isTrue);
    expect(
      File('${caseDir.path}\\唯一の旧データ.txt').readAsStringSync(),
      'keep-me',
    );
  });

  test('keeps previous when target is unknown after interrupted overwrite', () async {
    final root = await Directory.systemTemp.createTemp('eval_keep_prev_');
    addTearDown(() => root.delete(recursive: true));
    final staging = await Directory('${root.path}\\.srb-case-unknown').create();
    final previous = await Directory('${staging.path}\\previous').create();
    await File('${previous.path}\\old.txt').writeAsString('precious');

    final cleaned = await cleanupOrphanCaseStaging(root);
    expect(cleaned, 0);
    expect(staging.existsSync(), isTrue);
    expect(File('${previous.path}\\old.txt').readAsStringSync(), 'precious');
  });

  test('drops previous only after the new case folder is confirmed', () async {
    final root = await Directory.systemTemp.createTemp('eval_switched_');
    addTearDown(() => root.delete(recursive: true));
    final request = parseEvaluationRequest(_example)!;
    final caseDir = await Directory(
      '${root.path}\\${request.folderName}',
    ).create();
    await File('${caseDir.path}\\new-marker.txt').writeAsString('switched');
    final staging = await Directory('${root.path}\\.srb-case-done').create();
    await File('${staging.path}\\target.json').writeAsString(
      jsonEncode({
        'folderName': request.folderName,
        'projectNo': request.projectNo,
      }),
    );
    await Directory('${staging.path}\\previous').create();
    await File('${staging.path}\\previous\\old.txt').writeAsString('obsolete');

    final cleaned = await cleanupOrphanCaseStaging(root);
    expect(cleaned, 1);
    expect(staging.existsSync(), isFalse);
    expect(File('${caseDir.path}\\new-marker.txt').existsSync(), isTrue);
  });

  test('backs up an existing report and keeps its name', () async {
    final directory = await Directory.systemTemp.createTemp('eval_backup_');
    addTearDown(() => directory.delete(recursive: true));
    const reportName = '084316_271104_T01_北辰_森田様_端子_01';
    final report = File('${directory.path}\\$reportName.pptx');
    // Minimal zip with presentation.xml (landscape: cx > cy)
    final archive = Archive();
    final xml = utf8.encode(
      '<?xml version="1.0"?><p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
      '<p:sldSz cx="9144000" cy="6858000"/></p:presentation>',
    );
    archive.addFile(ArchiveFile('ppt/presentation.xml', xml.length, xml));
    final encoded = ZipEncoder().encode(archive);
    expect(encoded, isNotNull);
    await report.writeAsBytes(encoded!);

    final prepared = await prepareExistingEvaluationReport(
      reportDirectory: directory.path,
      now: DateTime(2027, 11, 4, 15, 30, 10),
    );
    expect(prepared.reportName, reportName);
    expect(prepared.paper, 'landscape');
    expect(prepared.backupPath, isNotNull);
    expect(File(prepared.backupPath!).existsSync(), isTrue);
    expect(report.existsSync(), isTrue);
  });

  test('renames the portrait report and the equipment list', () async {
    final directory = await Directory.systemTemp.createTemp('eval_rename_');
    addTearDown(() => directory.delete(recursive: true));
    await File('${directory.path}\\評価レポートPPT版_JP縦_230728.pptx').writeAsString('tate');
    await File('${directory.path}\\評価レポートPPT版_JP横_260318.pptx').writeAsString('yoko');
    await File('${directory.path}\\機器リスト_v69_admin.xlsm').writeAsString('list');
    await File('${directory.path}\\機器リスト.csv').writeAsString('csv');
    const reportName = '084316_271104_T01_北辰_森田様_端子_01';

    await renameEvaluationReportFiles(
      reportDirectory: directory.path,
      reportName: reportName,
      paper: 'portrait',
    );

    expect(File('${directory.path}\\$reportName.pptx').readAsStringSync(), 'tate');
    expect(File('${directory.path}\\機器リスト_$reportName.xlsm').readAsStringSync(), 'list');
    expect(File('${directory.path}\\評価レポートPPT版_JP横_260318.pptx').existsSync(), isTrue);
    expect(File('${directory.path}\\機器リスト.csv').existsSync(), isTrue);
    expect(File('${directory.path}\\評価レポートPPT版_JP縦_230728.pptx').existsSync(), isFalse);

    await renameEvaluationReportFiles(
      reportDirectory: directory.path,
      reportName: reportName,
      paper: 'landscape',
    );
    expect(File('${directory.path}\\$reportName.pptx').readAsStringSync(), 'tate');
    expect(File('${directory.path}\\評価レポートPPT版_JP横_260318.pptx').existsSync(), isTrue);

    final landscape = await Directory.systemTemp.createTemp('eval_rename_land_');
    addTearDown(() => landscape.delete(recursive: true));
    await File('${landscape.path}\\評価レポートPPT版_JP縦_230728.pptx').writeAsString('tate');
    await File('${landscape.path}\\評価レポートPPT版_JP横_260318.pptx').writeAsString('yoko');
    await File('${landscape.path}\\機器リスト_v69_admin.xlsm').writeAsString('list');
    await renameEvaluationReportFiles(
      reportDirectory: landscape.path,
      reportName: reportName,
      paper: 'landscape',
    );
    expect(File('${landscape.path}\\$reportName.pptx').readAsStringSync(), 'yoko');
    expect(File('${landscape.path}\\評価レポートPPT版_JP縦_230728.pptx').existsSync(), isTrue);
    expect(File('${landscape.path}\\機器リスト_$reportName.xlsm').readAsStringSync(), 'list');
  });

  test('shouldCloseWorkspaceWhenOpeningDifferentCase (UX-06)', () {
    expect(
      shouldCloseWorkspaceWhenOpeningDifferentCase(
        hasOpenProject: false,
        openReportDirectory: null,
        targetReportDirectory: r'C:\case-b\評価',
      ),
      isFalse,
    );
    expect(
      shouldCloseWorkspaceWhenOpeningDifferentCase(
        hasOpenProject: false,
        openReportDirectory: r'C:\case-a\評価',
        targetReportDirectory: r'C:\case-b\評価',
      ),
      isTrue,
    );
    expect(
      shouldCloseWorkspaceWhenOpeningDifferentCase(
        hasOpenProject: true,
        openReportDirectory: r'C:\case-a\評価',
        targetReportDirectory: r'C:\case-b\評価',
      ),
      isTrue,
    );
    expect(
      shouldCloseWorkspaceWhenOpeningDifferentCase(
        hasOpenProject: true,
        openReportDirectory: r'C:\case-a\評価',
        targetReportDirectory: r'C:\case-a\評価',
      ),
      isFalse,
    );
  });
}

List<Directory> _stagingDirs(Directory root) {
  return root
      .listSync(followLinks: false)
      .whereType<Directory>()
      .where((dir) {
        final name = dir.path.split(Platform.pathSeparator).last;
        return name.startsWith('.srb-case-');
      })
      .toList();
}

String _decodeUtf16Le(List<int> bytes) {
  expect(bytes[0], 0xFF);
  expect(bytes[1], 0xFE);
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  final units = <int>[];
  for (var i = 2; i + 1 < bytes.length; i += 2) {
    units.add(data.getUint16(i, Endian.little));
  }
  return String.fromCharCodes(units);
}
