import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/optical_layout.dart'
    show smartReportWorkspaceName;

/// 部品図の参照元。online = SharePoint List、offline = ローカルフォルダ。
const svgSourceOnline = 'online';
const svgSourceOffline = 'offline';

/// チームサイトの部品図 List。設定画面で URL / ID を確認・変更できる。
const defaultSvgListSite =
    'https://viscotech.sharepoint.com/sites/ViSCOEvalutionReportTemplate';
const defaultSvgListId = 'e453bf9b-2ca0-4e73-b2f1-c222bb69f132';
const defaultSvgListName = 'レポートテンプレート図形';

/// サインイン窓で接続する。アプリ登録は不要。
const svgAuthModeWebLogin = 'WebLogin';

/// 自社 Entra アプリ ID で接続する。
const svgAuthModeInteractive = 'Interactive';

String normalizeSvgAuthMode(String value) {
  if (value.trim().toLowerCase() == svgAuthModeInteractive.toLowerCase()) {
    return svgAuthModeInteractive;
  }
  return svgAuthModeWebLogin;
}

/// Microsoft が削除した PnP Management Shell の共通アプリ ID。テナントに存在しない。
const retiredPnpClientId = '31359c7f-bd7e-475c-86db-fdb8c937548e';

String normalizeClientId(String value) {
  return value.trim().replaceAll('{', '').replaceAll('}', '');
}

bool isUsableSvgClientId(String value) {
  final id = normalizeClientId(value).toLowerCase();
  return id.isNotEmpty && id != retiredPnpClientId;
}

const defaultDimColor = '#C000C0';
const defaultAxisColor = '#0070C0';
const defaultLightLabelColor = '#008000';

/// 個人の環境で変わる既定値。空欄はアプリ内蔵の場所とテンプレートを使う。
class ReportDefaults {
  const ReportDefaults({
    this.caseRoot = '',
    this.masterFolder = '',
    this.landscapePptx = '',
    this.portraitPptx = '',
    this.svgRoot = '',
    this.svgSource = svgSourceOnline,
    this.svgListSite = '',
    this.svgListId = '',
    this.svgListClientId = '',
    this.svgListAuthMode = '',
    this.dimColor = '',
    this.axisColor = '',
    this.lightLabelColor = '',
  });

  /// 案件フォルダを作る場所。空ならドキュメントの 01_評価。
  final String caseRoot;

  /// コピーするひな形フォルダ。空なら作成先の中の「●新規フォルダ」。
  final String masterFolder;

  /// 評価レポート横の PPTX。空なら同梱テンプレート。
  final String landscapePptx;

  /// 評価レポート縦の PPTX。空なら同梱テンプレート。
  final String portraitPptx;

  /// オフライン時の部品図フォルダ、またはオンライン同期のキャッシュ先。
  final String svgRoot;

  /// [svgSourceOnline] / [svgSourceOffline]。
  final String svgSource;

  /// SharePoint サイト URL（空なら既定）。
  final String svgListSite;

  /// List の GUID（空なら既定の「テンプレート図形」）。
  final String svgListId;

  /// 自社 Entra アプリのアプリケーション (クライアント) ID。
  final String svgListClientId;

  /// [svgAuthModeWebLogin] または [svgAuthModeInteractive]。空なら WebLogin。
  final String svgListAuthMode;

  /// 寸法線の色 #RRGGBB（空なら既定の紫）。
  final String dimColor;

  /// 光軸・カメララベルの色。
  final String axisColor;

  /// 照明ラベルの色。
  final String lightLabelColor;

  bool get usesOnlineSvg => svgSource.trim() != svgSourceOffline;

  String get caseRootOrDefault {
    final value = caseRoot.trim();
    if (value.isNotEmpty) return value;
    return defaultEvaluationRoot();
  }

  String? get masterFolderOrNull => _blankToNull(masterFolder);

  String get svgListSiteOrDefault {
    return _blankToNull(svgListSite) ?? defaultSvgListSite;
  }

  String get svgListIdOrDefault {
    return _blankToNull(svgListId) ?? defaultSvgListId;
  }

  String get svgListClientIdOrDefault {
    return normalizeClientId(svgListClientId);
  }

  String get svgListAuthModeOrDefault => normalizeSvgAuthMode(svgListAuthMode);

  String get dimColorOrDefault => _blankToNull(dimColor) ?? defaultDimColor;
  String get axisColorOrDefault => _blankToNull(axisColor) ?? defaultAxisColor;
  String get lightLabelColorOrDefault =>
      _blankToNull(lightLabelColor) ?? defaultLightLabelColor;

  /// オンライン時は同期キャッシュ、オフライン時は選んだフォルダ／環境変数。
  String? get svgRootOrNull {
    if (usesOnlineSvg) {
      final saved = _blankToNull(svgRoot);
      if (saved != null) return saved;
      return defaultOnlineSvgCache();
    }
    final saved = _blankToNull(svgRoot);
    if (saved != null) return saved;
    final env = Platform.environment['OPTICAL_LAYOUT_SVG_ROOT']?.trim();
    if (env == null || env.isEmpty) return null;
    return env;
  }

  /// optical_layout.json の appearance に書く色。
  Map<String, String> layoutAppearance() {
    return {
      'dim_color': dimColorOrDefault,
      'axis_color': axisColorOrDefault,
      'light_label_color': lightLabelColorOrDefault,
    };
  }

  /// [paper] が landscape / portrait で、設定があるときだけパスを返す。
  String? templateFor(String paper) {
    switch (paper) {
      case 'landscape':
        return _blankToNull(landscapePptx);
      case 'portrait':
        return _blankToNull(portraitPptx);
      default:
        return null;
    }
  }

  ReportDefaults copyWith({
    String? caseRoot,
    String? masterFolder,
    String? landscapePptx,
    String? portraitPptx,
    String? svgRoot,
    String? svgSource,
    String? svgListSite,
    String? svgListId,
    String? svgListClientId,
    String? svgListAuthMode,
    String? dimColor,
    String? axisColor,
    String? lightLabelColor,
  }) {
    return ReportDefaults(
      caseRoot: caseRoot ?? this.caseRoot,
      masterFolder: masterFolder ?? this.masterFolder,
      landscapePptx: landscapePptx ?? this.landscapePptx,
      portraitPptx: portraitPptx ?? this.portraitPptx,
      svgRoot: svgRoot ?? this.svgRoot,
      svgSource: svgSource ?? this.svgSource,
      svgListSite: svgListSite ?? this.svgListSite,
      svgListId: svgListId ?? this.svgListId,
      svgListClientId: svgListClientId ?? this.svgListClientId,
      svgListAuthMode: svgListAuthMode ?? this.svgListAuthMode,
      dimColor: dimColor ?? this.dimColor,
      axisColor: axisColor ?? this.axisColor,
      lightLabelColor: lightLabelColor ?? this.lightLabelColor,
    );
  }

  Map<String, String> toJson() {
    final payload = <String, String>{};
    void put(String key, String value) {
      final text = value.trim();
      if (text.isNotEmpty) payload[key] = text;
    }

    put('caseRoot', caseRoot);
    put('masterFolder', masterFolder);
    put('landscapePptx', landscapePptx);
    put('portraitPptx', portraitPptx);
    put('svgRoot', svgRoot);
    put('svgSource', svgSource);
    put('svgListSite', svgListSite);
    put('svgListId', svgListId);
    put('svgListClientId', svgListClientId);
    put('svgListAuthMode', svgListAuthMode);
    put('dimColor', dimColor);
    put('axisColor', axisColor);
    put('lightLabelColor', lightLabelColor);
    return payload;
  }

  static ReportDefaults fromJson(Object? decoded) {
    if (decoded is! Map) return const ReportDefaults();
    String read(String key) {
      final value = decoded[key];
      return value is String ? value.trim() : '';
    }

    final source = read('svgSource');
    return ReportDefaults(
      caseRoot: read('caseRoot'),
      masterFolder: read('masterFolder'),
      landscapePptx: read('landscapePptx'),
      portraitPptx: read('portraitPptx'),
      svgRoot: read('svgRoot'),
      svgSource: source.isEmpty ? svgSourceOnline : source,
      svgListSite: read('svgListSite'),
      svgListId: read('svgListId'),
      svgListClientId: read('svgListClientId'),
      svgListAuthMode: read('svgListAuthMode'),
      dimColor: read('dimColor'),
      axisColor: read('axisColor'),
      lightLabelColor: read('lightLabelColor'),
    );
  }
}

/// オンライン List を落とした部品図の既定キャッシュ。
String defaultOnlineSvgCache() {
  return '${smartReportStorageRoot()}${Platform.pathSeparator}svg_cache';
}

String? _blankToNull(String value) {
  final text = value.trim();
  if (text.isEmpty) return null;
  return text;
}

/// 選んだ既定値をユーザーごとに保存する。
class AppSettings extends ChangeNotifier {
  AppSettings({File? file}) : _fileOverride = file;

  static final AppSettings instance = AppSettings();

  final File? _fileOverride;
  ReportDefaults _defaults = const ReportDefaults();

  ReportDefaults get defaults => _defaults;

  Future<void> load() async {
    try {
      final file = _storage;
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      _defaults = ReportDefaults.fromJson(decoded);
      notifyListeners();
    } on IOException {
      return;
    } on FormatException {
      return;
    }
  }

  Future<void> save(ReportDefaults value) async {
    final next = ReportDefaults(
      caseRoot: value.caseRoot.trim(),
      masterFolder: value.masterFolder.trim(),
      landscapePptx: value.landscapePptx.trim(),
      portraitPptx: value.portraitPptx.trim(),
      svgRoot: value.svgRoot.trim(),
      svgSource: value.svgSource.trim().isEmpty
          ? svgSourceOnline
          : value.svgSource.trim(),
      svgListSite: value.svgListSite.trim(),
      svgListId: value.svgListId.trim(),
      svgListClientId: normalizeClientId(value.svgListClientId),
      svgListAuthMode: normalizeSvgAuthMode(value.svgListAuthMode),
      dimColor: value.dimColor.trim(),
      axisColor: value.axisColor.trim(),
      lightLabelColor: value.lightLabelColor.trim(),
    );
    final file = _storage;
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('.settings-');
    try {
      final pending = File('${staging.path}${Platform.pathSeparator}settings.json');
      await pending.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(next.toJson())}\n',
        flush: true,
      );
      await pending.rename(file.path);
      _defaults = next;
      notifyListeners();
    } finally {
      await staging.delete(recursive: true);
    }
  }

  File get _storage {
    final override = _fileOverride;
    if (override != null) return override;
    return File(
      '${smartReportStorageRoot()}${Platform.pathSeparator}settings.json',
    );
  }
}

/// レイアウト編集用の作業フォルダ。評価フォルダの外に置く。
String editorWorkspaceFor(String reportDirectory, {String? storageRoot}) {
  final root = storageRoot ?? smartReportStorageRoot();
  final key = _workspaceKey(reportDirectory);
  return '$root${Platform.pathSeparator}workspaces${Platform.pathSeparator}$key';
}

/// Keep project data and managed images together when an evaluation folder moves.
Future<String> resolveCaseWorkspace(String reportDirectory, {
  String? storageRoot,
  bool importLegacy = true,
}) async {
  final report = Directory(reportDirectory).absolute;
  final destination = Directory(
    '${report.path}${Platform.pathSeparator}$smartReportWorkspaceName',
  );
  if (await destination.exists()) return destination.path;
  final legacy = Directory(editorWorkspaceFor(reportDirectory, storageRoot: storageRoot));
  final staging = await report.createTemp('.workspace-');
  try {
    if (importLegacy && await File('${legacy.path}/project.json').exists()) {
      await for (final entity in legacy.list(recursive: true, followLinks: false)) {
        final relative = entity.path.substring(legacy.path.length + 1);
        final target = '${staging.path}/$relative';
        if (entity is Directory) {
          await Directory(target).create(recursive: true);
        } else if (entity is File) {
          await File(target).parent.create(recursive: true);
          await entity.copy(target);
        }
      }
      for (final suffix in ['', '.undo', '.redo']) {
        final file = File('${staging.path}/project.json$suffix');
        if (await file.exists()) {
          final updated = _rebaseLegacyProject(await file.readAsString(), legacy, report);
          await file.writeAsString(updated, flush: true);
        }
      }
      final history = File('${staging.path}/project.json.history.json');
      if (await history.exists()) {
        final entries = jsonDecode(await history.readAsString()) as Map;
        for (final key in ['undo', 'redo']) {
          final versions = entries[key] as List?;
          if (versions == null) continue;
          entries[key] = [
            for (final version in versions.cast<String>())
              base64Encode(utf8.encode(_rebaseLegacyProject(
                utf8.decode(base64Decode(version)), legacy, report,
              ))),
          ];
        }
        await history.writeAsString(jsonEncode(entries), flush: true);
      }
    }
    try {
      await staging.rename(destination.path);
    } on FileSystemException {
      if (!await destination.exists()) rethrow;
    }
    return destination.path;
  } finally {
    if (await staging.exists()) await staging.delete(recursive: true);
  }
}

String _rebaseLegacyProject(String source, Directory legacy, Directory report) {
  final document = jsonDecode(source) as Map;
  final assets = document['assets'];
  if (assets is List) {
    for (final asset in assets.whereType<Map>()) {
      final raw = asset['path'];
      if (raw is! String) continue;
      final resolved = legacy.uri.resolveUri(Uri.file(raw)).normalizePath();
      final uri = resolved.toString();
      if (uri.startsWith(legacy.uri.toString())) {
        asset['path'] = Uri.decodeComponent(uri.substring(legacy.uri.toString().length));
      } else if (uri.startsWith(report.uri.toString())) {
        asset['path'] = '../${Uri.decodeComponent(uri.substring(report.uri.toString().length))}';
      } else {
        asset['path'] = resolved.toFilePath();
      }
    }
  }
  return jsonEncode(document);
}

String smartReportStorageRoot() {
  final base =
      Platform.environment['APPDATA'] ??
      Platform.environment['HOME'] ??
      Directory.systemTemp.path;
  return '$base${Platform.pathSeparator}SmartReportBuilder';
}

const evaluationDirectoryFileName = 'evaluation_dir.txt';
const evaluationReportFileName = 'evaluation_report.txt';

/// 作業フォルダに、出力先にする評価フォルダを覚えておく。
Future<void> rememberEvaluationDirectory({
  required String workspace,
  required String evaluationDirectory,
}) async {
  final directory = Directory(workspace);
  await directory.create(recursive: true);
  await _writeIfChanged(
    File('${directory.path}${Platform.pathSeparator}$evaluationDirectoryFileName'),
    evaluationDirectory,
  );
}

/// 作業フォルダに、表紙を書いた評価レポートを覚えておく。
Future<void> rememberEvaluationReport({
  required String workspace,
  required String reportPath,
}) async {
  final directory = Directory(workspace);
  await directory.create(recursive: true);
  await _writeIfChanged(
    File('${directory.path}${Platform.pathSeparator}$evaluationReportFileName'),
    reportPath,
  );
}

Future<void> _writeIfChanged(File file, String content) async {
  try {
    if (await file.exists() && await file.readAsString() == content) return;
  } on FileSystemException {
    // 読めない場合は通常どおり書き込む。
  } on FormatException {
    // 文字コードが不正な場合も書き直す。
  }
  await file.writeAsString(content);
}

/// 作業フォルダに覚えた評価レポート。無い、または消えているときは null。
Future<String?> readEvaluationReport(String workspace) async {
  final file = File(
    '$workspace${Platform.pathSeparator}$evaluationReportFileName',
  );
  if (!await file.exists()) return null;
  final text = (await file.readAsString()).trim();
  if (text.isEmpty || !await File(text).exists()) return null;
  return text;
}

/// 作業フォルダに覚えた評価フォルダ。無い、または消えているときは null。
Future<String?> readEvaluationDirectory(String workspace) async {
  final file = File(
    '$workspace${Platform.pathSeparator}$evaluationDirectoryFileName',
  );
  if (!await file.exists()) return null;
  final text = (await file.readAsString()).trim();
  if (text.isEmpty || !await Directory(text).exists()) return null;
  return text;
}

/// 案件フォルダを作り直したときなど、残っている編集用フォルダを消す。
Future<void> clearEditorWorkspace(
  String reportDirectory, {
  String? storageRoot,
}) async {
  final directory = Directory(
    editorWorkspaceFor(reportDirectory, storageRoot: storageRoot),
  );
  if (await directory.exists()) {
    await directory.delete(recursive: true);
  }
}

/// 作業フォルダに project.json があり、JSON として Map として読めるか。
Future<bool> isReadableWorkspaceProject(String workspace) async {
  final file = File('$workspace${Platform.pathSeparator}project.json');
  if (!await file.exists()) return false;
  try {
    final decoded = jsonDecode(await file.readAsString());
    return decoded is Map;
  } on FormatException {
    return false;
  } on IOException {
    return false;
  }
}

/// 作業フォルダの project.json から用紙の向きを読む。無ければ null。
Future<String?> readWorkspacePaper(String workspace) async {
  final file = File('$workspace${Platform.pathSeparator}project.json');
  if (!await file.exists()) return null;
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map) return null;
    final design = decoded['designMaster'];
    if (design is! Map) return null;
    final orientation = design['orientation'];
    if (orientation is! String) return null;
    final value = orientation.trim();
    if (value.isEmpty) return null;
    return value;
  } on FormatException {
    return null;
  } on IOException {
    return null;
  }
}

/// 作業フォルダの project.json から結果レイアウトの型(プリセット)を推定する。
Future<String?> readWorkspacePreset(String workspace) async {
  final file = File('$workspace${Platform.pathSeparator}project.json');
  if (!await file.exists()) return null;
  try {
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map) return null;
    final layouts = decoded['layouts'];
    final first = layouts is List && layouts.isNotEmpty ? layouts.first : null;
    final master = first is Map ? first['contentMaster'] : decoded['contentMaster'];
    if (master is! Map) return null;
    final root = master['root'];
    if (_manuallyPlaced(root)) return 'custom';
    final name = '${master['name'] ?? ''}';
    if (name.contains('拡大')) return 'overall-zoom';
    final frames = _countImageFrames(root);
    if (frames <= 0) return null;
    final block = _imageBlock(root);
    if (block == null) return 'custom';
    if (block['kind'] == 'grid') {
      final columns = block['columns'];
      if (columns is! int || columns <= 0 || frames % columns != 0) return 'custom';
      final preset = 'grid-${frames ~/ columns}x$columns';
      return const {'grid-2x2', 'grid-2x3', 'grid-3x2', 'grid-3x3'}.contains(preset) ? preset : 'custom';
    }
    if (frames == 1) return 'horizontal-1';
    final direction = block['direction'];
    if (direction == 'vertical' && frames <= 3 || direction == 'horizontal' && frames <= 4) {
      return '$direction-$frames';
    }
    return 'custom';
  } on FormatException {
    return null;
  } on IOException {
    return null;
  }
}

bool _manuallyPlaced(Object? node) {
  if (node is! Map) return false;
  if (node['freeRect'] != null) return true;
  final children = node['children'];
  return children is List && children.any(_manuallyPlaced);
}

int _countImageFrames(Object? node) {
  if (node is! Map) return 0;
  final kind = '${node['kind'] ?? ''}';
  if (kind == 'image_frame') return 1;
  final children = node['children'];
  if (children is! List) return 0;
  var total = 0;
  for (final child in children) {
    total += _countImageFrames(child);
  }
  return total;
}

Map? _imageBlock(Object? node) {
  if (node is! Map) return null;
  final children = node['children'];
  if (children is! List) return null;
  if (children.isNotEmpty && children.every((child) => child is Map && child['kind'] == 'image_frame')) {
    return node;
  }
  for (final child in children) {
    final block = _imageBlock(child);
    if (block != null) return block;
  }
  return null;
}

String _workspaceKey(String reportDirectory) {
  final normalized = reportDirectory
      .replaceAll('/', '\\')
      .replaceAll(RegExp(r'\\+$'), '')
      .toLowerCase();
  var hash = 0xcbf29ce484222325;
  for (final unit in normalized.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x100000001b3) & 0x7fffffffffffffff;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}
