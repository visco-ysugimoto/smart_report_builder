import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:smart_report_preview/evaluation_request.dart';

/// 部品図の参照元。online = SharePoint List、offline = ローカルフォルダ。
const svgSourceOnline = 'online';
const svgSourceOffline = 'offline';

const defaultSvgListSite =
    'https://viscotech-my.sharepoint.com/personal/ysugimoto_visco-tech_com';
const defaultSvgListId = '9368fc65-4cf5-4bfd-9dbe-3519212e3209';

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
    _defaults = ReportDefaults(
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
      dimColor: value.dimColor.trim(),
      axisColor: value.axisColor.trim(),
      lightLabelColor: value.lightLabelColor.trim(),
    );
    notifyListeners();
    try {
      final file = _storage;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        '${const JsonEncoder.withIndent('  ').convert(_defaults.toJson())}\n',
      );
    } on IOException {
      return;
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
  await File(
    '${directory.path}${Platform.pathSeparator}$evaluationDirectoryFileName',
  ).writeAsString(evaluationDirectory);
}

/// 作業フォルダに、表紙を書いた評価レポートを覚えておく。
Future<void> rememberEvaluationReport({
  required String workspace,
  required String reportPath,
}) async {
  final directory = Directory(workspace);
  await directory.create(recursive: true);
  await File(
    '${directory.path}${Platform.pathSeparator}$evaluationReportFileName',
  ).writeAsString(reportPath);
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
    if (layouts is! List || layouts.isEmpty) return null;
    final first = layouts.first;
    if (first is! Map) return null;
    final master = first['contentMaster'];
    if (master is! Map) return null;
    final id = '${master['id'] ?? ''}';
    final name = '${master['name'] ?? ''}';
    if (id.contains('overall-zoom') || name.contains('拡大')) {
      return 'overall-zoom';
    }
    final root = master['root'];
    final frames = _countImageFrames(root);
    final arrangement = _arrangementOf(root);
    if (frames <= 0) return null;
    if (arrangement == 'grid' && frames == 4) return 'grid-2x2';
    if (arrangement == 'vertical') {
      return frames == 3 ? 'vertical-3' : 'vertical-2';
    }
    return switch (frames) {
      1 => 'horizontal-1',
      3 => 'horizontal-3',
      4 => 'horizontal-4',
      _ => 'horizontal-2',
    };
  } on FormatException {
    return null;
  } on IOException {
    return null;
  }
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

String? _arrangementOf(Object? node) {
  if (node is! Map) return null;
  final kind = '${node['kind'] ?? ''}';
  if (kind == 'grid') return 'grid';
  if (kind == 'stack') {
    final direction = '${node['direction'] ?? ''}';
    if (direction == 'vertical') return 'vertical';
    return 'horizontal';
  }
  final children = node['children'];
  if (children is! List) return null;
  for (final child in children) {
    final found = _arrangementOf(child);
    if (found != null) return found;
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
