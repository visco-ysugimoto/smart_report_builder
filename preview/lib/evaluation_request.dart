import 'dart:io';
import 'dart:typed_data';

/// 評価依頼書のテキストから、案件フォルダ名とレポート名を取り出す。
///
/// Power Automate のフォルダ作成と同じ規則。
/// フォルダ名は `0{案件No}_{正式取引先名}_{正式案件名}`。
/// レポート名は `0{案件No}_{yyMMdd}_T01_{正式取引先名}_{担当者}様_{正式案件名}_01`。
class EvaluationRequest {
  const EvaluationRequest({
    required this.projectNo,
    required this.projectName,
    required this.accountName,
    required this.contactName,
    required this.sourceText,
    this.itemName = '',
    this.workSize = '',
    this.inspection = '',
  });

  /// 案件No。依頼書の値そのもの（先頭の 0 は付けない）。
  final String projectNo;

  /// 正式案件名。
  final String projectName;

  /// 正式取引先名。
  final String accountName;

  /// 正式取引担当者名。末尾の「様」は除く。直前の空白は残す。
  final String contactName;

  /// アイテム名。表紙の製品名称に入れる。依頼書に無ければ空。
  final String itemName;

  /// ワークサイズ。表紙の製品サイズに入れる。依頼書に無ければ空。
  final String workSize;

  /// 検査内容。表紙の検査項目に入れる。依頼書に無ければ空。
  final String inspection;

  /// クリップボードの原文。
  final String sourceText;

  String get contactWithHonorific => '$contactName様';

  String get folderName =>
      '0${_segment(projectNo)}_${_segment(accountName)}_${_segment(projectName)}';

  String reportNameFor(DateTime date) {
    final stamp = formatYyMmDd(date);
    return '0${_segment(projectNo)}_${stamp}_T01_'
        '${_segment(accountName)}_${_segment(contactName, trimTrailing: false)}様_'
        '${_segment(projectName)}_01';
  }
}

/// 作成済み、または既にある案件フォルダ。
class EvaluationCase {
  const EvaluationCase({
    required this.request,
    required this.caseDirectory,
    required this.reportDirectory,
    required this.alreadyExisted,
    this.reportName,
  });

  final EvaluationRequest request;
  final String caseDirectory;

  /// アプリのプロジェクトを置く場所。通常は案件フォルダの「評価」。
  final String reportDirectory;
  final bool alreadyExisted;

  /// 今回新しく付けたレポート名。既存フォルダを開いただけのときは null。
  final String? reportName;
}

enum EvaluationFolderFailure {
  rootMissing,
  templateMissing,
  createFailed,
  reportFileMissing,
}

class EvaluationFolderException implements Exception {
  EvaluationFolderException(this.failure, [this.detail]);

  final EvaluationFolderFailure failure;
  final String? detail;

  @override
  String toString() {
    final extra = detail == null || detail!.isEmpty ? '' : ': $detail';
    return 'EvaluationFolderException(${failure.name}$extra)';
  }
}

/// 依頼書の本文から表紙に使う項目を読む。4 項目が足りなければ null。
EvaluationRequest? parseEvaluationRequest(String text) {
  final projectNo = _firstToken(_valueAfter(text, '案件No'));
  final projectName = _valueAfter(text, '正式案件名');
  final accountName = _valueAfter(text, '正式取引先名');
  final contactRaw = _valueAfter(text, '正式取引担当者名');
  if (projectNo == null ||
      projectName == null ||
      accountName == null ||
      contactRaw == null) {
    return null;
  }
  return EvaluationRequest(
    projectNo: projectNo,
    projectName: projectName,
    accountName: accountName,
    contactName: _stripTrailingHonorific(contactRaw),
    itemName: _valueAfter(text, 'アイテム名') ?? '',
    workSize: _valueAfter(text, 'ワークサイズ') ?? '',
    inspection: _valueAfter(text, '検査内容') ?? '',
    sourceText: text,
  );
}

/// レポート名の `T01` から版の数字を取る。マクロと同じく末尾 1 桁。
String editionFromReportName(String reportName) {
  final match = RegExp(r'_T(\d+)').firstMatch(reportName);
  if (match == null) return '1';
  final digits = match.group(1)!;
  return digits.substring(digits.length - 1);
}

/// 表紙の日付。`yyyy/MM/dd`。
String formatCoverDate(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year/$month/$day';
}

/// `Documents\01_評価`。テストでは使わず、画面の初期値だけに使う。
String defaultEvaluationRoot() {
  final profile = Platform.environment['USERPROFILE'];
  if (profile != null && profile.isNotEmpty) {
    return '$profile${Platform.pathSeparator}Documents${Platform.pathSeparator}01_評価';
  }
  final home = Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    return '$home${Platform.pathSeparator}Documents${Platform.pathSeparator}01_評価';
  }
  return r'C:\Users\ysugimoto.VISCO\Documents\01_評価';
}

String formatYyMmDd(DateTime date) {
  final year = (date.year % 100).toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year$month$day';
}

/// ひな形をコピーして案件フォルダを作る。同じ案件Noのフォルダがあればそれを返す。
Future<EvaluationCase> createEvaluationCase({
  required EvaluationRequest request,
  required String rootPath,
  String? masterFolder,
  DateTime? now,
}) async {
  final root = Directory(rootPath);
  if (!await root.exists()) {
    throw EvaluationFolderException(EvaluationFolderFailure.rootMissing);
  }
  final existing = findExistingCase(root, request.projectNo);
  if (existing != null) {
    return EvaluationCase(
      request: request,
      caseDirectory: existing.path,
      reportDirectory: reportDirectoryOf(existing),
      alreadyExisted: true,
    );
  }
  final template = await _templateFolder(root, masterFolder);
  if (template == null) {
    throw EvaluationFolderException(EvaluationFolderFailure.templateMissing);
  }
  final created = Directory(
    '${root.path}${Platform.pathSeparator}${request.folderName}',
  );
  try {
    await created.create();
    await for (final entity in template.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = _baseName(entity.path);
      await _copyDirectory(
        Directory(entity.path),
        Directory('${created.path}${Platform.pathSeparator}$name'),
      );
    }
    final requestFile = File(
      '${created.path}${Platform.pathSeparator}評価依頼書.txt',
    );
    final body = request.sourceText.endsWith('\n')
        ? request.sourceText
        : '${request.sourceText}\r\n';
    await requestFile.writeAsBytes(_encodeUtf16Le(body));
  } catch (error) {
    if (await created.exists()) {
      await created.delete(recursive: true);
    }
    if (error is EvaluationFolderException) rethrow;
    throw EvaluationFolderException(
      EvaluationFolderFailure.createFailed,
      error.toString(),
    );
  }
  final clock = now ?? DateTime.now();
  return EvaluationCase(
    request: request,
    caseDirectory: created.path,
    reportDirectory: reportDirectoryOf(created),
    alreadyExisted: false,
    reportName: request.reportNameFor(clock),
  );
}

/// 評価フォルダ内の機器リスト xlsm。レポート名付きを優先する。
Future<String?> findEquipmentXlsm({
  required String reportDirectory,
  String? reportName,
}) async {
  final directory = Directory(reportDirectory);
  if (!await directory.exists()) return null;
  final files = <File>[];
  await for (final entity in directory.list(followLinks: false)) {
    if (entity is File) files.add(entity);
  }
  if (reportName != null && reportName.isNotEmpty) {
    final exact = '機器リスト_$reportName.xlsm';
    for (final file in files) {
      if (_baseName(file.path) == exact) return file.path;
    }
  }
  for (final file in files) {
    final name = _baseName(file.path);
    if (name.startsWith('機器リスト') && _extension(name) == '.xlsm') {
      return file.path;
    }
  }
  return null;
}

/// 選んだ向きの評価レポートと機器リストを、レポート名に合わせる。
///
/// 縦は `評価レポートPPT版_JP縦*.pptx`、横は `評価レポートPPT版_JP横*.pptx`。
/// 機器リストは `機器リスト*.xlsm` を `機器リスト_{レポート名}.xlsm` にする。
Future<void> renameEvaluationReportFiles({
  required String reportDirectory,
  required String reportName,
  required String paper,
}) async {
  final directory = Directory(reportDirectory);
  if (!await directory.exists()) {
    throw EvaluationFolderException(EvaluationFolderFailure.reportFileMissing);
  }
  final pptxPrefix = switch (paper) {
    'portrait' => '評価レポートPPT版_JP縦',
    'landscape' => '評価レポートPPT版_JP横',
    _ => null,
  };
  if (pptxPrefix == null) {
    throw EvaluationFolderException(EvaluationFolderFailure.reportFileMissing);
  }
  final files = <File>[];
  await for (final entity in directory.list(followLinks: false)) {
    if (entity is File) files.add(entity);
  }
  final pptxName = '$reportName.pptx';
  final xlsmName = '機器リスト_$reportName.xlsm';
  final pptx = _pickFile(
    files,
    pptxName,
    (name) => name.startsWith(pptxPrefix) && _extension(name) == '.pptx',
  );
  final xlsm = _pickFile(
    files,
    xlsmName,
    (name) => name.startsWith('機器リスト') && _extension(name) == '.xlsm',
  );
  if (pptx == null || xlsm == null) {
    throw EvaluationFolderException(EvaluationFolderFailure.reportFileMissing);
  }
  await _renameTo(pptx, directory, pptxName);
  await _renameTo(xlsm, directory, xlsmName);
}

File? _pickFile(List<File> files, String target, bool Function(String name) match) {
  for (final file in files) {
    final name = _baseName(file.path);
    if (name != target && match(name)) return file;
  }
  for (final file in files) {
    if (_baseName(file.path) == target) return file;
  }
  return null;
}

Future<void> _renameTo(File file, Directory directory, String target) async {
  if (_baseName(file.path) == target) return;
  final destination = File('${directory.path}${Platform.pathSeparator}$target');
  if (await destination.exists()) {
    await destination.delete();
  }
  await file.rename(destination.path);
}

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0) return '';
  return name.substring(dot).toLowerCase();
}

Directory? findExistingCase(Directory root, String projectNo) {
  final prefix = '0${_segment(projectNo)}_';
  final exact = '0${_segment(projectNo)}';
  for (final entity in root.listSync(followLinks: false)) {
    if (entity is! Directory) continue;
    final name = _baseName(entity.path);
    if (name == exact || name.startsWith(prefix)) {
      return Directory(entity.path);
    }
  }
  return null;
}

Future<Directory?> _templateFolder(Directory root, String? masterFolder) async {
  final master = masterFolder?.trim() ?? '';
  if (master.isEmpty) return findTemplateFolder(root);
  final directory = Directory(master);
  if (!await directory.exists()) return null;
  return directory;
}

Directory? findTemplateFolder(Directory root) {
  final matches = <Directory>[];
  for (final entity in root.listSync(followLinks: false)) {
    if (entity is Directory && _baseName(entity.path).startsWith('●新規フォルダ')) {
      matches.add(Directory(entity.path));
    }
  }
  if (matches.isEmpty) return null;
  for (final dir in matches) {
    if (_baseName(dir.path).contains('コピーしてお使いください')) return dir;
  }
  return matches.first;
}

/// プロジェクトの置き場。`評価` があればそこ、無ければ案件フォルダ直下。
String reportDirectoryOf(Directory caseDirectory) {
  final report = Directory(
    '${caseDirectory.path}${Platform.pathSeparator}評価',
  );
  if (report.existsSync()) return report.path;
  return caseDirectory.path;
}

String? _valueAfter(String text, String label) {
  final match = RegExp('$label.*?[：:]([^\\r\\n]*)').firstMatch(text);
  final value = match?.group(1)?.trim();
  if (value == null || value.isEmpty) return null;
  return value;
}

String? _firstToken(String? value) {
  if (value == null) return null;
  final token = value.split(RegExp(r'\s+')).first.trim();
  if (token.isEmpty) return null;
  return token;
}

String _stripTrailingHonorific(String value) {
  if (value.endsWith('様')) {
    return value.substring(0, value.length - 1);
  }
  return value;
}

String _segment(String value, {bool trimTrailing = true}) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    if (rune < 0x20 || r'\/:*?"<>|'.contains(char)) {
      buffer.write('_');
    } else {
      buffer.write(char);
    }
  }
  var result = buffer.toString().trimLeft();
  if (trimTrailing) {
    result = result.trimRight();
    while (result.endsWith('.')) {
      result = result.substring(0, result.length - 1).trimRight();
    }
  }
  return result;
}

String _baseName(String path) {
  final separator = path.lastIndexOf(Platform.pathSeparator);
  if (separator < 0) return path;
  return path.substring(separator + 1);
}

Future<void> _copyDirectory(Directory source, Directory destination) async {
  await destination.create(recursive: true);
  await for (final entity in source.list(followLinks: false)) {
    final name = _baseName(entity.path);
    final target = '${destination.path}${Platform.pathSeparator}$name';
    if (entity is Directory) {
      await _copyDirectory(Directory(entity.path), Directory(target));
    } else if (entity is File) {
      await entity.copy(target);
    }
  }
}

List<int> _encodeUtf16Le(String text) {
  final units = text.codeUnits;
  final bytes = Uint8List(2 + units.length * 2);
  bytes[0] = 0xFF;
  bytes[1] = 0xFE;
  final data = ByteData.sublistView(bytes);
  for (var i = 0; i < units.length; i++) {
    data.setUint16(2 + i * 2, units[i], Endian.little);
  }
  return bytes;
}
