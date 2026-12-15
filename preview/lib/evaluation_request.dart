import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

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

/// 案件フォルダの標準作成先（このPCの `Documents\01_評価`）。
///
/// 実行環境のユーザープロファイルから組み立てる。個人名の直書きはしない。
String defaultEvaluationRoot() {
  final profile = Platform.environment['USERPROFILE'];
  if (profile != null && profile.isNotEmpty) {
    return '$profile${Platform.pathSeparator}Documents${Platform.pathSeparator}01_評価';
  }
  final home = Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    return '$home${Platform.pathSeparator}Documents${Platform.pathSeparator}01_評価';
  }
  // プロファイルが取れないときの汎用フォールバック（個人アカウント名を埋め込まない）
  if (Platform.isWindows) {
    final drive = Platform.environment['SystemDrive'] ?? 'C:';
    return '$drive${Platform.pathSeparator}Users${Platform.pathSeparator}Public'
        '${Platform.pathSeparator}Documents${Platform.pathSeparator}01_評価';
  }
  return '${Platform.pathSeparator}tmp${Platform.pathSeparator}01_評価';
}

String formatYyMmDd(DateTime date) {
  final year = (date.year % 100).toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year$month$day';
}

/// ひな形をコピーして案件フォルダを作る。
///
/// 同じ案件Noのフォルダがあるとき:
/// - [overwrite] が false(既定) → 既存を返す(`alreadyExisted: true`)
/// - [overwrite] が true → 既存を消して、選んだひな形から作り直す
Future<EvaluationCase> createEvaluationCase({
  required EvaluationRequest request,
  required String rootPath,
  String? masterFolder,
  DateTime? now,
  bool overwrite = false,
}) async {
  final root = Directory(rootPath);
  if (!await root.exists()) {
    throw EvaluationFolderException(EvaluationFolderFailure.rootMissing);
  }
  await cleanupOrphanCaseStaging(root);
  final existing = findExistingCase(root, request.projectNo);
  if (existing != null && !overwrite) {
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
  // ひな形コピーと上書き時の旧案件退避用。切り替え／復元が確認できるまで previous は消さない。
  final staging = await root.createTemp('.srb-case-');
  final separator = Platform.pathSeparator;
  final prepared = Directory('${staging.path}${separator}new');
  Directory? backup;
  var switchConfirmed = false;
  var restoreConfirmed = false;
  try {
    await _writeStagingTarget(
      staging,
      folderName: request.folderName,
      projectNo: request.projectNo,
    );
    await prepared.create();
    await for (final entity in template.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final name = _baseName(entity.path);
      await _copyDirectory(
        Directory(entity.path),
        Directory('${prepared.path}${Platform.pathSeparator}$name'),
      );
    }
    final requestFile = File(
      '${prepared.path}${Platform.pathSeparator}評価依頼書.txt',
    );
    final body = request.sourceText.endsWith('\n')
        ? request.sourceText
        : '${request.sourceText}\r\n';
    await requestFile.writeAsBytes(_encodeUtf16Le(body));
    if (existing != null) {
      backup = await existing.rename('${staging.path}${separator}previous');
    }
    try {
      if (await created.exists()) {
        throw FileSystemException('Destination exists', created.path);
      }
      await prepared.rename(created.path);
      switchConfirmed = true;
    } catch (_) {
      if (backup != null) {
        await backup.rename(existing!.path);
        backup = null;
        restoreConfirmed = true;
      }
      rethrow;
    }
  } catch (error) {
    if (error is EvaluationFolderException) rethrow;
    throw EvaluationFolderException(
      EvaluationFolderFailure.createFailed,
      error.toString(),
    );
  } finally {
    // previous が残っている途中停止状態では消さず、次回の掃除／復旧に委ねる。
    if (switchConfirmed || restoreConfirmed || backup == null) {
      final previous = Directory('${staging.path}${separator}previous');
      if (switchConfirmed || restoreConfirmed || !await previous.exists()) {
        await _deleteQuietly(staging);
      }
    }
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

/// 評価フォルダ内の既存レポート情報(上書きしないで開くとき用)。
class ExistingEvaluationReport {
  const ExistingEvaluationReport({
    required this.reportPath,
    required this.reportName,
    required this.paper,
    this.backupPath,
  });

  final String reportPath;
  final String reportName;
  final String paper;
  final String? backupPath;
}

/// 既存の評価レポート pptx を探し、用紙を読み、バックアップを取る。
Future<ExistingEvaluationReport> prepareExistingEvaluationReport({
  required String reportDirectory,
  DateTime? now,
}) async {
  final pptx = await findEvaluationReportPptx(reportDirectory);
  if (pptx == null) {
    throw EvaluationFolderException(EvaluationFolderFailure.reportFileMissing);
  }
  final paper = await detectPaperFromPptx(pptx.path);
  if (paper == null) {
    throw EvaluationFolderException(EvaluationFolderFailure.reportFileMissing);
  }
  final name = _baseName(pptx.path);
  final reportName = name.toLowerCase().endsWith('.pptx')
      ? name.substring(0, name.length - 5)
      : name;
  final backup = await backupEvaluationReport(pptx, now: now);
  return ExistingEvaluationReport(
    reportPath: pptx.path,
    reportName: reportName,
    paper: paper,
    backupPath: backup?.path,
  );
}

/// 評価フォルダ内の評価レポート pptx。リネーム済みを優先し、なければテンプレ名。
Future<File?> findEvaluationReportPptx(String reportDirectory) async {
  final directory = Directory(reportDirectory);
  if (!await directory.exists()) return null;
  final files = <File>[];
  await for (final entity in directory.list(followLinks: false)) {
    if (entity is File && _extension(_baseName(entity.path)) == '.pptx') {
      files.add(entity);
    }
  }
  if (files.isEmpty) return null;
  File? renamed;
  File? landscape;
  File? portrait;
  for (final file in files) {
    final name = _baseName(file.path);
    if (name.startsWith('評価レポートPPT版_JP横')) {
      landscape ??= file;
    } else if (name.startsWith('評価レポートPPT版_JP縦')) {
      portrait ??= file;
    } else {
      renamed ??= file;
    }
  }
  return renamed ?? landscape ?? portrait;
}

/// pptx のスライドサイズから用紙向きを読む。読めなければ null。
Future<String?> detectPaperFromPptx(String pptxPath) async {
  try {
    final zipBytes = await File(pptxPath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final entry = archive.findFile('ppt/presentation.xml');
    if (entry == null) return null;
    final content = utf8.decode(entry.content);
    final tag = RegExp(r'<p:sldSz\b[^>]*/?>').firstMatch(content)?.group(0);
    if (tag == null) return null;
    final cx = int.tryParse(
      RegExp(r'\bcx="(\d+)"').firstMatch(tag)?.group(1) ?? '',
    );
    final cy = int.tryParse(
      RegExp(r'\bcy="(\d+)"').firstMatch(tag)?.group(1) ?? '',
    );
    if (cx == null || cy == null || cx <= 0 || cy <= 0) return null;
    return cy > cx ? 'portrait' : 'landscape';
  } catch (_) {
    return null;
  }
}

/// 評価レポートのバックアップを `バックアップ/` に作る。
Future<File?> backupEvaluationReport(File report, {DateTime? now}) async {
  if (!await report.exists()) return null;
  final parent = Directory(report.parent.path);
  final backupDir = Directory(
    '${parent.path}${Platform.pathSeparator}バックアップ',
  );
  await backupDir.create(recursive: true);
  final clock = now ?? DateTime.now();
  final stamp =
      '${formatYyMmDd(clock)}_'
      '${clock.hour.toString().padLeft(2, '0')}'
      '${clock.minute.toString().padLeft(2, '0')}'
      '${clock.second.toString().padLeft(2, '0')}';
  final base = _baseName(report.path);
  final stem = base.toLowerCase().endsWith('.pptx')
      ? base.substring(0, base.length - 5)
      : base;
  final destination = File(
    '${backupDir.path}${Platform.pathSeparator}${stem}_$stamp.pptx',
  );
  await report.copy(destination.path);
  return destination;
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
    if (_baseName(file.path) == target) return file;
  }
  for (final file in files) {
    if (match(_baseName(file.path))) return file;
  }
  return null;
}

Future<void> _renameTo(File file, Directory directory, String target) async {
  if (_baseName(file.path) == target) return;
  final destination = File('${directory.path}${Platform.pathSeparator}$target');
  if (await destination.exists()) {
    throw FileSystemException('Destination exists', destination.path);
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
    if (name.startsWith('.srb-case-')) continue;
    if (name == exact || name.startsWith(prefix)) {
      return Directory(entity.path);
    }
  }
  return null;
}

/// 中断などで残った `.srb-case-*` を評価ルートから掃除／復旧する。
///
/// `previous` がある場合は、新フォルダへの切り替え確認か旧フォルダ復元が
/// できるまで削除しない。削除できた staging 件数を返す。
Future<int> cleanupOrphanCaseStaging(Directory root) async {
  if (!await root.exists()) return 0;
  var removed = 0;
  await for (final entity in root.list(followLinks: false)) {
    if (entity is! Directory) continue;
    if (!_baseName(entity.path).startsWith('.srb-case-')) continue;
    final staging = Directory(entity.path);
    final canDelete = await _resolveOrphanStaging(root, staging);
    if (!canDelete) continue;
    await _deleteQuietly(staging);
    if (!await staging.exists()) removed += 1;
  }
  return removed;
}

/// staging の行き先を記録する（途中停止時の復旧用）。
Future<void> _writeStagingTarget(
  Directory staging, {
  required String folderName,
  required String projectNo,
}) async {
  final file = File(
    '${staging.path}${Platform.pathSeparator}target.json',
  );
  await file.writeAsString(
    jsonEncode({
      'folderName': folderName,
      'projectNo': projectNo,
    }),
  );
}

Map<String, String>? _readStagingTarget(Directory staging) {
  final file = File(
    '${staging.path}${Platform.pathSeparator}target.json',
  );
  if (!file.existsSync()) return null;
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map) return null;
    final folderName = decoded['folderName']?.toString();
    final projectNo = decoded['projectNo']?.toString();
    if (folderName == null || folderName.isEmpty) return null;
    return {
      'folderName': folderName,
      'projectNo': projectNo ?? '',
    };
  } catch (_) {
    return null;
  }
}

/// orphan staging を復旧し、staging ごと消してよいか返す。
///
/// - `previous` なし → 消してよい
/// - 案件フォルダが既にある → 切り替え済みなので previous は破棄してよい
/// - 案件フォルダが無い → previous を復元できれば消してよい。復元不能なら残す
Future<bool> _resolveOrphanStaging(Directory root, Directory staging) async {
  final separator = Platform.pathSeparator;
  final previous = Directory('${staging.path}${separator}previous');
  if (!await previous.exists()) return true;

  final target = _readStagingTarget(staging);
  final folderName = target?['folderName'];
  if (folderName == null || folderName.isEmpty) {
    // 行き先不明の previous は唯一のコピーの可能性があるので残す。
    return false;
  }
  final caseDir = Directory('${root.path}$separator$folderName');
  if (await caseDir.exists()) {
    // 新フォルダへの切り替え済み → previous は破棄してよい。
    return true;
  }
  try {
    await previous.rename(caseDir.path);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> _deleteQuietly(Directory directory) async {
  try {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  } catch (_) {
    // ロック中などは次の作成時に orphan 掃除で再試行する。
  }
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

/// 別案件フォルダを開く前にワークスペースを閉じる必要があるか（UX-06）。
bool shouldCloseWorkspaceWhenOpeningDifferentCase({
  required bool hasOpenProject,
  required String? openReportDirectory,
  required String targetReportDirectory,
}) {
  if (openReportDirectory == targetReportDirectory) return false;
  return hasOpenProject || openReportDirectory != null;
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
