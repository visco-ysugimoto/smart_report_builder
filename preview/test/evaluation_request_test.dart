import 'dart:io';
import 'dart:typed_data';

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
    expect(File('${directory.path}\\$reportName.pptx').readAsStringSync(), 'yoko');
    expect(File('${directory.path}\\評価レポートPPT版_JP横_260318.pptx').existsSync(), isFalse);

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
