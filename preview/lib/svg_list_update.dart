import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/roi_persist.dart' show pythonExecutableNearLayout;

/// SharePoint List とローカル svg_cache の差分。
class SvgListDiff {
  const SvgListDiff({
    required this.ok,
    required this.added,
    required this.changed,
    required this.removed,
    required this.remoteCount,
    required this.localCount,
    required this.hasUpdates,
    this.error,
    this.message,
  });

  final bool ok;
  final List<String> added;
  final List<String> changed;
  final List<String> removed;
  final int remoteCount;
  final int localCount;
  final bool hasUpdates;
  final String? error;
  final String? message;

  factory SvgListDiff.fromJson(Map<String, dynamic> json) {
    List<String> paths(Object? raw) {
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item != null) item.toString().replaceAll('\\', '/'),
      ];
    }

    final added = paths(json['added']);
    final changed = paths(json['changed']);
    final removed = paths(json['removed']);
    final has = json['has_updates'];
    return SvgListDiff(
      ok: json['ok'] == true,
      added: added,
      changed: changed,
      removed: removed,
      remoteCount: json['remote_count'] is int ? json['remote_count'] as int : 0,
      localCount: json['local_count'] is int ? json['local_count'] as int : 0,
      hasUpdates: has is bool
          ? has
          : (added.isNotEmpty || changed.isNotEmpty || removed.isNotEmpty),
      error: json['error']?.toString(),
      message: json['message']?.toString(),
    );
  }

  static SvgListDiff? tryParse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    // ログ行が混ざる場合は最後の JSON オブジェクトを拾う。
    final start = trimmed.lastIndexOf('{');
    if (start < 0) return null;
    try {
      final decoded = jsonDecode(trimmed.substring(start));
      if (decoded is! Map) return null;
      return SvgListDiff.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      return null;
    }
  }
}

const bundledSvgCacheAssetPrefix = 'assets/bundled_svg_cache/';

/// 保存先キャッシュが空のときだけ、同梱 assets からシードする。
/// 既に SVG がある場合は触らない（ユーザー／同期キャッシュ優先）。
Future<bool> seedBundledSvgCacheIfEmpty({
  String? cacheDir,
  AssetBundle? bundle,
  Iterable<String>? assetKeys,
}) async {
  final target = Directory(cacheDir ?? defaultOnlineSvgCache());
  if (await _hasLocalSvg(target)) return false;
  final assetBundle = bundle ?? rootBundle;
  final List<String> keys;
  if (assetKeys != null) {
    keys = assetKeys
        .where(
          (key) =>
              key.startsWith(bundledSvgCacheAssetPrefix) &&
              key.toLowerCase().endsWith('.svg'),
        )
        .toList()
      ..sort();
  } else {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(assetBundle);
      keys = manifest
          .listAssets()
          .where(
            (key) =>
                key.startsWith(bundledSvgCacheAssetPrefix) &&
                key.toLowerCase().endsWith('.svg'),
          )
          .toList()
        ..sort();
    } catch (_) {
      return false;
    }
  }
  if (keys.isEmpty) return false;
  await target.create(recursive: true);
  var wrote = 0;
  for (final key in keys) {
    final relative = key.substring(bundledSvgCacheAssetPrefix.length);
    if (relative.isEmpty || relative.endsWith('/')) continue;
    final out = File(
      '${target.path}${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    await out.parent.create(recursive: true);
    final data = await assetBundle.load(key);
    await out.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    wrote++;
  }
  return wrote > 0;
}

Future<bool> _hasLocalSvg(Directory root) async {
  if (!await root.exists()) return false;
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final name = entity.path.replaceAll('\\', '/');
    if (!name.toLowerCase().endsWith('.svg')) continue;
    final rel = name.substring(root.path.replaceAll('\\', '/').length);
    if (rel.contains('/_')) continue;
    return true;
  }
  return false;
}

/// バックグラウンド差分確認。失敗時は null（バッジも出さない）。
Future<SvgListDiff?> checkSvgListUpdates({
  String? cacheDir,
  String? site,
  String? listId,
  String? clientId,
  String? authMode,
  bool allowLoginPrompt = true,
  Duration timeout = const Duration(minutes: 10),
  String? pythonExecutable,
}) async {
  final defaults = AppSettings.instance.defaults;
  if (!defaults.usesOnlineSvg) return null;
  final resolvedSite = (site ?? defaults.svgListSiteOrDefault).trim();
  final resolvedListId = (listId ?? defaults.svgListIdOrDefault).trim();
  final resolvedClientId = normalizeClientId(
    clientId ?? defaults.svgListClientIdOrDefault,
  );
  final resolvedAuthMode = normalizeSvgAuthMode(
    authMode ?? defaults.svgListAuthModeOrDefault,
  );
  if (resolvedSite.isEmpty || resolvedListId.isEmpty) return null;
  if (resolvedAuthMode == svgAuthModeInteractive &&
      !isUsableSvgClientId(resolvedClientId)) {
    return null;
  }
  if (!allowLoginPrompt && resolvedAuthMode == svgAuthModeWebLogin) {
    return null;
  }
  final out = (cacheDir ?? defaults.svgRootOrNull ?? defaultOnlineSvgCache()).trim();
  if (out.isEmpty) return null;

  final python =
      pythonExecutable ??
      pythonExecutableNearLayout(
        '${Directory.current.path}${Platform.pathSeparator}layout.json',
      ) ??
      'python';
  try {
    await Directory(out).create(recursive: true);
    final result = await Process.run(
      python,
      [
        '-m',
        'smart_report_builder.roi_edit',
        'sync-svg-list',
        '--out',
        out,
        '--site',
        resolvedSite,
        '--list-id',
        resolvedListId,
        '--client-id',
        resolvedClientId,
        '--auth-mode',
        resolvedAuthMode,
        '--check-only',
      ],
      workingDirectory: Directory.current.path,
      environment: const {
        'PYTHONIOENCODING': 'utf-8',
        'PYTHONUTF8': '1',
      },
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(timeout);
    final fromStdout = SvgListDiff.tryParse(result.stdout.toString());
    if (fromStdout != null) return fromStdout;
    final jsonFile = File(
      '$out${Platform.pathSeparator}check_list.json',
    );
    if (await jsonFile.exists()) {
      final parsed = SvgListDiff.tryParse(await jsonFile.readAsString());
      if (parsed != null) return parsed;
    }
    return null;
  } catch (_) {
    return null;
  }
}
