import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/project_json.dart';

AppLocalizations get _l => AppLocale.current;

/// この PC の VTV（viscotech）が置く task フォルダ。
const defaultVtvTaskRoot = r'C:\viscotech\task';

/// 一覧に一度に載せる画像の上限。
const maxLibraryImages = 2000;

const maxZipEntryBytes = 512 * 1024 * 1024;

const libraryImageExtensions = {
  '.png',
  '.jpg',
  '.jpeg',
  '.bmp',
  '.gif',
  '.tif',
  '.tiff',
  '.webp',
};

enum LibrarySourceKind { folder, files, vtv, taskFile }

class LibraryImage {
  const LibraryImage({
    required this.id,
    required this.name,
    required this.sourceId,
    this.assetId,
    this.filePath,
    this.archiveEntry,
    this.importedPath,
    this.group = '',
    this.task = '',
    this.listName = '',
    this.listComment,
    this.listIndex,
    this.note = '',
    this.source = '',
    this.included = true,
  });

  final String id;
  final String name;
  final String sourceId;
  final String? assetId;
  final String? filePath;
  final String? archiveEntry;
  final String? importedPath;
  final String group;
  final String task;
  final String listName;
  final String? listComment;
  final int? listIndex;
  final String note;
  final String source;
  final bool included;

  LibraryImage copyWith({
    bool? included,
    int? listIndex,
    String? listComment,
    bool clearComment = false,
  }) {
    return LibraryImage(
      id: id,
      name: name,
      sourceId: sourceId,
      assetId: assetId,
      filePath: filePath,
      archiveEntry: archiveEntry,
      importedPath: importedPath,
      group: group,
      task: task,
      listName: listName,
      listComment: clearComment ? null : (listComment ?? this.listComment),
      listIndex: listIndex ?? this.listIndex,
      note: note,
      source: source,
      included: included ?? this.included,
    );
  }
}

class LibraryGroup {
  const LibraryGroup({
    required this.id,
    required this.label,
    required this.images,
  });

  final String id;
  final String label;
  final List<LibraryImage> images;
}

class LibrarySource {
  const LibrarySource({
    required this.id,
    required this.kind,
    required this.label,
    required this.origin,
    required this.groups,
    this.zipCatalog,
    this.zipPath,
    this.truncated = false,
  });

  final String id;
  final LibrarySourceKind kind;
  final String label;
  final String origin;
  final List<LibraryGroup> groups;
  final ZipCatalog? zipCatalog;
  final String? zipPath;
  final bool truncated;

  int get imageCount =>
      groups.fold(0, (sum, group) => sum + group.images.length);
}

/// 保存済みの素材から、画面を開き直しても残る画像一覧を作る。
LibrarySource? librarySourceFromProject({
  required String projectJson,
  required String projectDirectory,
  String sourceId = 'project-assets',
}) {
  final decoded = decodeProjectJson(projectJson);
  if (decoded is! Map) return null;
  final assets = decoded['assets'];
  if (assets is! List || assets.isEmpty) return null;
  final rows = <_ProjectAsset>[];
  for (final raw in assets) {
    if (raw is! Map) continue;
    final stored = raw['path']?.toString() ?? '';
    if (stored.isEmpty) continue;
    final index = raw['listIndex'];
    rows.add(
      _ProjectAsset(
        assetId: raw['id'] as String?,
        path: _resolveStoredPath(stored, projectDirectory),
        name: (raw['fileName'] ?? raw['displayName'] ?? '').toString(),
        group: raw['group']?.toString() ?? '',
        task: raw['task']?.toString() ?? '',
        listName: raw['listName']?.toString() ?? '',
        listComment: raw['listComment']?.toString(),
        listIndex: index is num ? index.toInt() : rows.length + 1,
        note: raw['note']?.toString() ?? '',
        label: _projectAssetLabel(raw),
      ),
    );
  }
  if (rows.isEmpty) return null;
  rows.sort((a, b) => a.listIndex.compareTo(b.listIndex));
  final grouped = <String, List<_ProjectAsset>>{};
  for (final row in rows) {
    grouped.putIfAbsent(row.label, () => []).add(row);
  }
  final groups = [
    for (final entry in grouped.entries)
      LibraryGroup(
        id: '$sourceId:${entry.key}',
        label: entry.key,
        images: [
          for (final row in entry.value)
            LibraryImage(
              id: row.assetId == null ? '$sourceId:${row.listIndex}:${row.path}' : '$sourceId:${row.assetId}',
              assetId: row.assetId,
              name: row.name.isEmpty
                  ? row.path.split(RegExp(r'[\\/]')).last
                  : row.name,
              sourceId: sourceId,
              filePath: row.path,
              group: row.group,
              task: row.task,
              listName: row.listName,
              listComment: row.listComment,
              listIndex: row.listIndex,
              note: row.note,
              source: 'folder',
            ),
        ],
      ),
  ];
  return LibrarySource(
    id: sourceId,
    kind: LibrarySourceKind.files,
    label: '登録した画像',
    origin: projectDirectory,
    groups: groups,
  );
}

/// スライド枠に割り当てられた素材に対応する、画像ソース側の画像 ID。
///
/// 未割り当て、またはトレイに無い場合は null。
String? libraryImageIdForBoundFrame({
  required String frameId,
  required String? projectJson,
  required String? projectDirectory,
  required String? preferredSlideId,
  required Iterable<LibrarySource> sources,
}) {
  if (frameId.isEmpty || projectJson == null) return null;
  final decoded = decodeProjectJson(projectJson);
  if (decoded is! Map) return null;
  final assetId = _boundAssetIdForFrame(
    decoded,
    frameId: frameId,
    preferredSlideId: preferredSlideId,
  );
  if (assetId == null || assetId.isEmpty) return null;

  for (final source in sources) {
    for (final group in source.groups) {
      for (final image in group.images) {
        if (image.assetId == assetId) return image.id;
      }
    }
  }

  final assets = decoded['assets'];
  if (assets is! List || projectDirectory == null) return null;
  String? storedPath;
  for (final raw in assets.whereType<Map>()) {
    if (raw['id']?.toString() == assetId) {
      storedPath = raw['path']?.toString();
      break;
    }
  }
  if (storedPath == null || storedPath.isEmpty) return null;
  final resolved = _normalizedPath(
    _resolveStoredPath(storedPath, projectDirectory),
  );
  for (final source in sources) {
    for (final group in source.groups) {
      for (final image in group.images) {
        final path = image.filePath ?? image.importedPath;
        if (path != null && _normalizedPath(path) == resolved) {
          return image.id;
        }
      }
    }
  }
  return null;
}

String? _boundAssetIdForFrame(
  Map decoded, {
  required String frameId,
  required String? preferredSlideId,
}) {
  String? fromBindings(Object? bindings) {
    if (bindings is! List) return null;
    for (final binding in bindings.whereType<Map>()) {
      if (binding['elementId']?.toString() != frameId) continue;
      final assetId = binding['assetId']?.toString();
      if (assetId != null && assetId.isNotEmpty) return assetId;
    }
    return null;
  }

  final slides = decoded['slides'];
  if (slides is List) {
    Map? preferred;
    for (final raw in slides.whereType<Map>()) {
      if (raw['id']?.toString() == preferredSlideId) {
        preferred = raw;
        break;
      }
    }
    if (preferred != null) {
      final hit = fromBindings(
        preferred['slide'] is Map ? (preferred['slide'] as Map)['bindings'] : null,
      );
      if (hit != null) return hit;
    }
    for (final raw in slides.whereType<Map>()) {
      final slide = raw['slide'];
      if (slide is! Map) continue;
      final hit = fromBindings(slide['bindings']);
      if (hit != null) return hit;
    }
  }
  final single = decoded['slide'];
  if (single is Map) return fromBindings(single['bindings']);
  return null;
}

class _ProjectAsset {
  const _ProjectAsset({
    required this.assetId,
    required this.path,
    required this.name,
    required this.group,
    required this.task,
    required this.listName,
    required this.listComment,
    required this.listIndex,
    required this.note,
    required this.label,
  });

  final String? assetId;
  final String path;
  final String name;
  final String group;
  final String task;
  final String listName;
  final String? listComment;
  final int listIndex;
  final String note;
  final String label;
}

String _projectAssetLabel(Map raw) {
  final comment = raw['listComment']?.toString() ?? '';
  if (comment.isNotEmpty) return comment;
  final name = raw['listName']?.toString() ?? '';
  if (name.isNotEmpty) return name;
  final group = raw['group']?.toString() ?? '';
  final task = raw['task']?.toString() ?? '';
  if (group.isNotEmpty || task.isNotEmpty) return '$group / $task';
  return '画像';
}

String resolveLibraryPath(String stored, String directory) =>
    _resolveStoredPath(stored, directory);

String _resolveStoredPath(String stored, String directory) {
  final normalized = stored.replaceAll('\\', '/');
  final absolute =
      normalized.startsWith('/') ||
      normalized.startsWith('//') ||
      RegExp(r'^[A-Za-z]:/').hasMatch(normalized);
  if (absolute || directory.isEmpty) {
    return stored.replaceAll('/', Platform.pathSeparator);
  }
  final base = directory.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  final parts = [...base.split('/'), ...normalized.split('/')];
  final stack = <String>[];
  for (final part in parts) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (stack.isNotEmpty && !stack.last.endsWith(':')) stack.removeLast();
      continue;
    }
    stack.add(part);
  }
  return stack.join(Platform.pathSeparator);
}

class NamedGroup {
  const NamedGroup(
    this.label,
    this.names, {
    this.listName = '',
    this.listComment,
    this.indexes = const {},
    this.notes = const {},
  });

  final String label;
  final List<String> names;
  final String listName;
  final String? listComment;
  final Map<String, int> indexes;
  final Map<String, String> notes;
}

class TaskReference {
  const TaskReference({
    required this.listName,
    required this.refs,
    this.listComment,
    this.fileNotes = const {},
  });

  final String listName;
  final String? listComment;
  final List<String> refs;

  /// FILE= のあとに書かれた Comment=。キーは FILE= の表記。
  final Map<String, String> fileNotes;

  String displayName(String baseLabel) {
    final comment = listComment?.trim() ?? '';
    if (comment.isEmpty) {
      return listName.isEmpty ? baseLabel : '$baseLabel / $listName';
    }
    return '$baseLabel / $comment';
  }
}

class ZipEntry {
  const ZipEntry({
    required this.name,
    required this.method,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localHeaderOffset,
    required this.encrypted,
  });

  final String name;
  final int method;
  final int compressedSize;
  final int uncompressedSize;
  final int localHeaderOffset;
  final bool encrypted;
}

class ZipCatalog {
  ZipCatalog({required this.filePath, required List<ZipEntry> entries})
    : byName = {for (final entry in entries) entry.name: entry};

  final String filePath;
  final Map<String, ZipEntry> byName;
}

bool isLibraryImagePath(String path) {
  final normalized = path.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  final dot = normalized.lastIndexOf('.');
  if (dot < 0 || dot < slash) {
    return false;
  }
  return libraryImageExtensions.contains(
    normalized.substring(dot).toLowerCase(),
  );
}

class PathClassification {
  const PathClassification({required this.byGroupId, required this.unmatched});

  final Map<String, List<String>> byGroupId;
  final List<String> unmatched;
}

/// ファイル名に分類名が含まれる画像を、そのコメントのグループへ振り分ける。
///
/// 長い分類名を優先する。英数字だけの 1 文字は誤って当たるので使わない。
PathClassification classifyPathsByFileName(
  List<String> paths,
  List<LibraryGroup> groups,
) {
  final tokens = <({String groupId, String token})>[];
  for (final group in groups) {
    final token = commentToken(group);
    if (token == null || !_usableCommentToken(token)) continue;
    tokens.add((groupId: group.id, token: token.toLowerCase()));
  }
  tokens.sort((a, b) => b.token.length.compareTo(a.token.length));
  final byGroupId = <String, List<String>>{};
  final unmatched = <String>[];
  for (final path in paths) {
    if (!isLibraryImagePath(path)) continue;
    final name = libraryBaseName(path).toLowerCase();
    String? hit;
    for (final item in tokens) {
      if (name.contains(item.token)) {
        hit = item.groupId;
        break;
      }
    }
    if (hit == null) {
      unmatched.add(path);
    } else {
      byGroupId.putIfAbsent(hit, () => []).add(path);
    }
  }
  return PathClassification(byGroupId: byGroupId, unmatched: unmatched);
}

bool isCatchAllGroup(LibraryGroup group) {
  final label = group.label.trim();
  return label == 'その他' || label.endsWith(' / その他');
}

String? commentToken(LibraryGroup group) {
  if (group.images.isNotEmpty) {
    final comment = group.images.first.listComment?.trim() ?? '';
    if (comment.isNotEmpty) return comment;
    final listName = group.images.first.listName.trim();
    if (listName.isNotEmpty) return listName;
  }
  const marker = ' / ';
  final at = group.label.lastIndexOf(marker);
  if (at < 0) {
    if (group.images.isNotEmpty || isCatchAllGroup(group)) return null;
    final label = group.label.trim();
    if (label.isEmpty) return null;
    return label;
  }
  final tail = group.label.substring(at + marker.length).trim();
  if (tail.isEmpty || tail == 'その他') return null;
  return tail;
}

bool _usableCommentToken(String token) {
  if (token.runes.any((rune) => rune > 127)) return true;
  return token.length >= 2;
}

bool sourceGroupsByComment(LibrarySource source) {
  if (source.kind == LibrarySourceKind.vtv ||
      source.kind == LibrarySourceKind.taskFile) {
    return true;
  }
  return source.groups.any((group) {
    if (group.images.any(
      (image) => (image.listComment ?? '').trim().isNotEmpty,
    )) {
      return true;
    }
    return group.images.isEmpty && commentToken(group) != null;
  });
}

const _filenameNoise = {
  'img',
  'image',
  'images',
  'dsc',
  'pic',
  'pics',
  'photo',
  'photos',
  'copy',
  'scan',
  'camera',
};

/// フォルダ内の画像を、ファイル名の分類語で分ける。
///
/// 「傷」「汚れ」のような語は1枚でも分類にする。英数字の語は2枚以上で共通するときだけ分類にする。
/// 分類語が1つも無いときは null を返し、呼び出し側がサブフォルダ分けを使う。
List<LibraryGroup>? groupsByFilename({
  required String sourceId,
  required List<String> paths,
}) {
  final tokensByPath = <String, List<String>>{};
  final display = <String, String>{};
  final counts = <String, int>{};
  for (final path in paths) {
    if (!isLibraryImagePath(path)) continue;
    final tokens = filenameCategoryTokens(path);
    tokensByPath[path] = tokens;
    for (final token in tokens.toSet()) {
      counts[token] = (counts[token] ?? 0) + 1;
      display.putIfAbsent(token, () => _tokenDisplay(path, token));
    }
  }
  final chosen = <String, String?>{};
  var categorized = 0;
  for (final entry in tokensByPath.entries) {
    final token = _pickCategoryToken(entry.value, counts);
    chosen[entry.key] = token;
    if (token != null) categorized += 1;
  }
  if (categorized == 0) return null;
  final buckets = <String, List<String>>{};
  final other = <String>[];
  for (final entry in chosen.entries) {
    final token = entry.value;
    if (token == null) {
      other.add(entry.key);
    } else {
      buckets.putIfAbsent(token, () => []).add(entry.key);
    }
  }
  final keys = buckets.keys.toList()..sort();
  final groups = <LibraryGroup>[
    for (final token in keys)
      _folderGroup(sourceId, display[token] ?? token, buckets[token]!, token),
  ];
  if (other.isNotEmpty) {
    groups.add(_folderGroup(sourceId, 'その他', other, null));
  }
  return groups;
}

List<String> filenameCategoryTokens(String path) {
  final stem = _fileStem(path);
  final parts = stem.split(RegExp(r'[\s_\-・･．.]+'));
  final tokens = <String>[];
  for (final part in parts) {
    final token = part.trim().toLowerCase();
    if (!_usableCategoryToken(token)) continue;
    tokens.add(token);
  }
  return tokens;
}

bool _usableCategoryToken(String token) {
  if (token.isEmpty || _filenameNoise.contains(token)) return false;
  if (RegExp(r'^\d+$').hasMatch(token)) return false;
  return _usableCommentToken(token);
}

String? _pickCategoryToken(List<String> tokens, Map<String, int> counts) {
  if (tokens.isEmpty) return null;
  final unique = tokens.toSet().toList();
  int rank(String token) {
    var value = token.length;
    if ((counts[token] ?? 0) >= 2) value += 1000;
    if (_isJapaneseToken(token)) value += 10000;
    return value;
  }

  unique.sort((a, b) => rank(b).compareTo(rank(a)));
  for (final token in unique) {
    if (_isJapaneseToken(token) || (counts[token] ?? 0) >= 2) return token;
  }
  return null;
}

bool _isJapaneseToken(String token) => token.runes.any((rune) => rune > 127);

String _tokenDisplay(String path, String token) {
  final stem = _fileStem(path);
  final match = RegExp(
    RegExp.escape(token),
    caseSensitive: false,
  ).firstMatch(stem);
  if (match == null) return token;
  return stem.substring(match.start, match.end);
}

String _fileStem(String path) {
  final base = libraryBaseName(path);
  final dot = base.lastIndexOf('.');
  if (dot <= 0) return base;
  return base.substring(0, dot);
}

LibraryGroup _folderGroup(
  String sourceId,
  String label,
  List<String> paths,
  String? comment,
) {
  final sorted = [...paths]
    ..sort(
      (a, b) => libraryBaseName(
        a,
      ).toLowerCase().compareTo(libraryBaseName(b).toLowerCase()),
    );
  return LibraryGroup(
    id: '$sourceId:${comment ?? 'other'}',
    label: label,
    images: [
      for (var index = 0; index < sorted.length; index++)
        LibraryImage(
          id: '$sourceId:${comment ?? 'other'}:${sorted[index]}',
          name: libraryBaseName(sorted[index]),
          sourceId: sourceId,
          filePath: sorted[index],
          listComment: comment,
          listIndex: index + 1,
          source: 'folder',
        ),
    ],
  );
}

List<LibraryImage> imagesForGroup({
  required String sourceId,
  required LibraryGroup group,
  required List<String> paths,
  required Set<String> existingPaths,
}) {
  final sample = group.images.isEmpty ? null : group.images.first;
  var nextIndex = 0;
  for (final image in group.images) {
    final index = image.listIndex ?? 0;
    if (index > nextIndex) nextIndex = index;
  }
  final images = <LibraryImage>[];
  final seen = {...existingPaths};
  for (final path in paths) {
    if (!isLibraryImagePath(path)) continue;
    final key = _normalizedPath(path);
    if (!seen.add(key)) continue;
    nextIndex += 1;
    images.add(
      LibraryImage(
        id: '$sourceId:${group.id}:$path',
        name: libraryBaseName(path),
        sourceId: sourceId,
        filePath: path,
        group: sample?.group ?? '',
        task: sample?.task ?? '',
        listName: sample?.listName ?? '',
        listComment: (sample?.listComment?.trim().isNotEmpty ?? false)
            ? sample!.listComment
            : commentToken(group),
        listIndex: nextIndex,
        note: '',
        source: sample?.source.isNotEmpty == true ? sample!.source : 'folder',
      ),
    );
  }
  return images;
}

String _normalizedPath(String path) => path.replaceAll('\\', '/').toLowerCase();

Set<String> libraryPathsIn(LibrarySource source) {
  return {
    for (final group in source.groups)
      for (final image in group.images)
        if (image.filePath != null) _normalizedPath(image.filePath!),
  };
}

/// 名前フィルタに合うライブラリ画像 ID。空フィルタは全件。
Set<String> libraryImageIdsMatchingNameFilter(
  Iterable<LibrarySource> sources,
  String filter,
) {
  final normalized = filter.trim().toLowerCase();
  return {
    for (final source in sources)
      for (final group in source.groups)
        for (final image in group.images)
          if (normalized.isEmpty ||
              image.name.toLowerCase().contains(normalized))
            image.id,
  };
}

String _encodePowerShell(String script) {
  final units = script.codeUnits;
  final bytes = Uint8List(units.length * 2);
  for (var index = 0; index < units.length; index++) {
    bytes[index * 2] = units[index] & 0xff;
    bytes[index * 2 + 1] = (units[index] >> 8) & 0xff;
  }
  return base64Encode(bytes);
}

/// クリップボードの画像ファイル、またはコピーされた画像を一時 PNG にして返す。
Future<List<String>> clipboardImagePaths(Directory directory) async {
  await directory.create(recursive: true);
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final png = File(
    '${directory.path}${Platform.pathSeparator}clipboard_$stamp.png',
  );
  final pngLiteral = png.path.replaceAll("'", "''");
  // スクリプトファイルは実行ポリシーで止まる。コマンドとして渡すと、この起動だけが対象になる。
  final script =
      """
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
\$files = [System.Windows.Forms.Clipboard]::GetFileDropList()
if (\$files -ne \$null -and \$files.Count -gt 0) {
  foreach (\$file in \$files) { Write-Output \$file }
  exit 0
}
if ([System.Windows.Forms.Clipboard]::ContainsImage()) {
  \$image = [System.Windows.Forms.Clipboard]::GetImage()
  if (\$image -eq \$null) { exit 2 }
  \$image.Save('$pngLiteral', [System.Drawing.Imaging.ImageFormat]::Png)
  Write-Output '$pngLiteral'
  exit 0
}
exit 2
""";
  final result = await Process.run('powershell.exe', [
    '-STA',
    '-NoProfile',
    '-ExecutionPolicy',
    'Bypass',
    '-EncodedCommand',
    _encodePowerShell(script),
  ]);
  if (result.exitCode == 2) {
    throw FormatException(_l.errClipboardEmpty);
  }
  if (result.exitCode != 0) {
    final message = result.stderr.toString().trim();
    throw FormatException(message.isEmpty ? _l.errClipboardRead : message);
  }
  final paths = [
    for (final line in result.stdout.toString().split(RegExp(r'\r?\n')))
      if (line.trim().isNotEmpty && isLibraryImagePath(line.trim()))
        line.trim(),
  ];
  if (paths.isEmpty) {
    throw FormatException(_l.errClipboardEmpty);
  }
  return paths;
}

String libraryBaseName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}

/// FILE= の並びを優先し、載っていない画像は名前順で後ろに足す。
/// 参照リストが複数あるときはリストごとに分け、残りを「その他」にする。
List<NamedGroup> arrangeImageGroups({
  required String baseLabel,
  required List<String> names,
  required List<TaskReference> references,
}) {
  final usable = [
    for (final reference in references)
      if (reference.refs.isNotEmpty) reference,
  ];
  if (usable.isEmpty) {
    final sorted = _sortNames(names);
    return [NamedGroup(baseLabel, sorted, indexes: _positionalIndexes(sorted))];
  }
  if (usable.length == 1) {
    final reference = usable.single;
    final comment = reference.listComment?.trim() ?? '';
    final ordered = _orderByRefs(names, reference.refs);
    return [
      NamedGroup(
        comment.isEmpty ? baseLabel : '$baseLabel / $comment',
        ordered,
        listName: reference.listName,
        listComment: comment.isEmpty ? null : comment,
        indexes: _fileOrderIndexes(names, reference.refs),
        notes: _notesForNames(names, reference.fileNotes),
      ),
    ];
  }
  final used = <String>{};
  final groups = <NamedGroup>[];
  for (final reference in usable) {
    final ordered = <String>[];
    final byLower = {
      for (final name in names) libraryBaseName(name).toLowerCase(): name,
    };
    for (final ref in reference.refs) {
      final match = byLower[libraryBaseName(ref).toLowerCase()];
      if (match != null && used.add(match)) {
        ordered.add(match);
      }
    }
    if (ordered.isNotEmpty) {
      groups.add(
        NamedGroup(
          reference.displayName(baseLabel),
          ordered,
          listName: reference.listName,
          listComment: reference.listComment,
          indexes: _fileOrderIndexes(names, reference.refs),
          notes: _notesForNames(ordered, reference.fileNotes),
        ),
      );
    }
  }
  final rest = [
    for (final name in names)
      if (!used.contains(name)) name,
  ];
  if (rest.isNotEmpty) {
    final sorted = _sortNames(rest);
    groups.add(
      NamedGroup(
        '$baseLabel / その他',
        sorted,
        indexes: _positionalIndexes(sorted),
      ),
    );
  }
  if (groups.isEmpty) {
    return [NamedGroup(baseLabel, _sortNames(names))];
  }
  return groups;
}

/// 最初の FILE= より前の Comment= は一覧名。FILE= のあと次の FILE= までの Comment= はその画像のコメント。
/// それ以外の行は使わない。
TaskReference parseTaskListText(List<int> bytes, {String listName = ''}) {
  final text = _decodeTaskText(bytes);
  final comments = <String>[];
  final files = <String>[];
  final notes = <String, List<String>>{};
  String? currentFile;
  var seenFile = false;
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final commentAt = line.indexOf('Comment=');
    final fileAt = line.indexOf('FILE=');
    if (commentAt >= 0 && (fileAt < 0 || commentAt < fileAt)) {
      final value = line.substring(commentAt + 'Comment='.length).trim();
      if (value.isEmpty) {
        continue;
      }
      if (!seenFile || currentFile == null) {
        comments.add(value);
      } else {
        notes.putIfAbsent(currentFile, () => []).add(value);
      }
      continue;
    }
    if (fileAt < 0) {
      continue;
    }
    final name = line.substring(fileAt + 'FILE='.length).trim();
    if (name.isEmpty) {
      continue;
    }
    seenFile = true;
    currentFile = name;
    files.add(name);
  }
  return TaskReference(
    listName: listName,
    listComment: comments.isEmpty ? null : comments.join(' / '),
    refs: files,
    fileNotes: {
      for (final entry in notes.entries) entry.key: entry.value.join(' / '),
    },
  );
}

Map<String, String> _notesForNames(
  List<String> names,
  Map<String, String> fileNotes,
) {
  if (fileNotes.isEmpty) {
    return const {};
  }
  final byBase = <String, String>{};
  for (final entry in fileNotes.entries) {
    byBase[libraryBaseName(entry.key).toLowerCase()] = entry.value;
  }
  return {
    for (final name in names)
      if (byBase.containsKey(libraryBaseName(name).toLowerCase()))
        name: byBase[libraryBaseName(name).toLowerCase()]!,
  };
}

List<String> parseFileReferences(List<int> bytes) {
  return parseTaskListText(bytes).refs;
}

/// `viscotech/task/g01/03/img/a.bmp` を `g01/03` にする。
String taskGroupLabel(String entryName) {
  final normalized = entryName.replaceAll('\\', '/');
  final match = RegExp(
    r'(?:^|/)viscotech/task/(g\d+)/([^/]+)(?:/([^/]+))?/',
    caseSensitive: false,
  ).firstMatch(normalized);
  if (match == null) {
    final slash = normalized.lastIndexOf('/');
    if (slash <= 0) {
      return '画像';
    }
    return normalized.substring(0, slash);
  }
  final group = match.group(1)!;
  final task = match.group(2)!;
  final middle = match.group(3);
  if (middle == null || middle.isEmpty || middle.toLowerCase() == 'img') {
    return '$group/$task';
  }
  return '$group/$task/$middle';
}

String? resolveVtvTaskRoot(String input) {
  final direct = Directory(input);
  if (!direct.existsSync()) {
    return null;
  }
  if (_isTaskRoot(direct)) {
    return direct.path;
  }
  final nested = Directory(_join(direct.path, 'task'));
  if (nested.existsSync() && _isTaskRoot(nested)) {
    return nested.path;
  }
  return null;
}

Future<LibrarySource> loadFolderImages({
  required String sourceId,
  required String folderPath,
  int maxImages = maxLibraryImages,
}) async {
  final root = Directory(folderPath);
  if (!root.existsSync()) {
    throw FormatException(_l.errFolderMissing);
  }
  final files = <File>[];
  var truncated = false;
  await _walkImages(root, 0, (file) {
    if (files.length >= maxImages) {
      truncated = true;
      return false;
    }
    files.add(file);
    return true;
  });
  if (files.isEmpty) {
    throw FormatException(_l.errFolderNoImages);
  }
  final byName = groupsByFilename(
    sourceId: sourceId,
    paths: [for (final file in files) file.path],
  );
  final groups = byName ?? _groupsBySubfolder(sourceId, root.path, files);
  return LibrarySource(
    id: sourceId,
    kind: LibrarySourceKind.folder,
    label: root.path,
    origin: root.path,
    groups: groups,
    truncated: truncated,
  );
}

List<LibraryGroup> _groupsBySubfolder(
  String sourceId,
  String rootPath,
  List<File> files,
) {
  final byDir = <String, List<File>>{};
  for (final file in files) {
    byDir.putIfAbsent(_relativeDir(rootPath, file.path), () => []).add(file);
  }
  final keys = byDir.keys.toList()..sort();
  return [
    for (final key in keys)
      LibraryGroup(
        id: '$sourceId:$key',
        label: key.isEmpty ? libraryBaseName(rootPath) : key,
        images: [
          for (var index = 0; index < byDir[key]!.length; index++)
            LibraryImage(
              id: '$sourceId:${byDir[key]![index].path}',
              name: libraryBaseName(byDir[key]![index].path),
              sourceId: sourceId,
              filePath: byDir[key]![index].path,
              listIndex: index + 1,
              source: 'folder',
            ),
        ],
      ),
  ];
}

LibrarySource sourceFromFiles({
  required String sourceId,
  required List<String> paths,
}) {
  final images = [
    for (final path in paths)
      if (isLibraryImagePath(path))
        LibraryImage(
          id: '$sourceId:$path',
          name: libraryBaseName(path),
          sourceId: sourceId,
          filePath: path,
        ),
  ];
  final numbered = [
    for (var index = 0; index < images.length; index++)
      LibraryImage(
        id: images[index].id,
        name: images[index].name,
        sourceId: images[index].sourceId,
        filePath: images[index].filePath,
        listIndex: index + 1,
      ),
  ];
  if (numbered.isEmpty) {
    throw FormatException(_l.errNoImageFiles);
  }
  final label = numbered.length == 1
      ? numbered.single.name
      : 'ファイル ${numbered.length} 件';
  return LibrarySource(
    id: sourceId,
    kind: LibrarySourceKind.files,
    label: label,
    origin: paths.join('|'),
    groups: [
      LibraryGroup(id: '$sourceId:files', label: label, images: numbered),
    ],
  );
}

Future<LibrarySource> loadVtvImages({
  required String sourceId,
  required String root,
  required String groupNumber,
  required String taskNumber,
  int maxImages = maxLibraryImages,
}) async {
  final taskRoot = resolveVtvTaskRoot(root);
  if (taskRoot == null) {
    throw FormatException(_l.errVtvRoot);
  }
  final located = findVtvTaskImageDirectory(
    taskRoot,
    groupNumber: groupNumber,
    taskNumber: taskNumber,
  );
  if (located == null) {
    throw FormatException(_l.errVtvFolder(groupNumber, taskNumber));
  }
  final files = await _imageFilesIn(located.img);
  if (files.isEmpty) {
    throw FormatException(_l.errVtvNoImages(groupNumber, taskNumber));
  }
  final refs = await _txtReferences(located.img);
  final label =
      '${libraryBaseName(located.group.path)}/${libraryBaseName(located.task.path)}';
  final arranged = arrangeImageGroups(
    baseLabel: label,
    names: [for (final file in files) file.path],
    references: refs,
  );
  final parts = _groupAndTask(label);
  final built = _groupsFromNames(
    sourceId: sourceId,
    arranged: arranged,
    maxImages: maxImages,
    fileForName: (name) => name,
    group: parts.$1,
    task: parts.$2,
    source: 'folder',
  );
  return LibrarySource(
    id: sourceId,
    kind: LibrarySourceKind.vtv,
    label: label,
    origin: taskRoot,
    groups: built.groups,
    truncated: built.truncated,
  );
}

class VtvTaskLocation {
  const VtvTaskLocation({
    required this.group,
    required this.task,
    required this.img,
  });

  final Directory group;
  final Directory task;
  final Directory img;
}

VtvTaskLocation? findVtvTaskImageDirectory(
  String taskRoot, {
  required String groupNumber,
  required String taskNumber,
}) {
  final group = _matchNumberedDirectory(
    Directory(taskRoot),
    groupNumber,
    prefix: 'g',
  );
  if (group == null) {
    return null;
  }
  final task = _matchNumberedDirectory(group, taskNumber, prefix: '');
  if (task == null) {
    return null;
  }
  final img = Directory(_join(task.path, 'img'));
  if (!img.existsSync()) {
    return null;
  }
  return VtvTaskLocation(group: group, task: task, img: img);
}

Future<LibrarySource> loadTaskFileImages({
  required String sourceId,
  required String filePath,
  required String groupNumber,
  required String taskNumber,
  int maxImages = maxLibraryImages,
}) => Isolate.run(() => _loadTaskFileImages(
  sourceId: sourceId, filePath: filePath, groupNumber: groupNumber,
  taskNumber: taskNumber, maxImages: maxImages,
));


LibrarySource _loadTaskFileImages({
  required String sourceId,
  required String filePath,
  required String groupNumber,
  required String taskNumber,
  int maxImages = maxLibraryImages,
}) {
  final catalog = readZipCatalog(filePath);
  final imagesByDir = <String, List<ZipEntry>>{};
  final txtByDir = <String, List<ZipEntry>>{};
  for (final entry in catalog.byName.values) {
    if (entry.encrypted || entry.name.endsWith('/')) {
      continue;
    }
    if (!_entryInTask(entry.name, groupNumber, taskNumber)) {
      continue;
    }
    final directory = _entryDir(entry.name);
    if (entry.name.toLowerCase().endsWith('.txt')) {
      txtByDir.putIfAbsent(directory, () => []).add(entry);
      continue;
    }
    if (!isLibraryImagePath(entry.name)) {
      continue;
    }
    imagesByDir.putIfAbsent(directory, () => []).add(entry);
  }
  final directories = imagesByDir.keys.toList()..sort();
  final groups = <LibraryGroup>[];
  var count = 0;
  var truncated = false;
  for (final directory in directories) {
    final entries = imagesByDir[directory]!;
    final references = <TaskReference>[];
    final txts = txtByDir[directory] ?? <ZipEntry>[];
    txts.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final txt in txts) {
      if (txt.uncompressedSize > 1024 * 1024) {
        continue;
      }
      final stem = libraryBaseName(txt.name);
      final dot = stem.lastIndexOf('.');
      final listName = dot > 0 ? stem.substring(0, dot) : stem;
      final parsed = parseTaskListText(
        readZipEntry(catalog.filePath, txt),
        listName: listName,
      );
      if (parsed.refs.isEmpty) {
        continue;
      }
      references.add(parsed);
    }
    final sample = entries.first.name;
    final arranged = arrangeImageGroups(
      baseLabel: taskGroupLabel(sample),
      names: [for (final entry in entries) entry.name],
      references: references,
    );
    final parts = _groupAndTask(taskGroupLabel(sample));
    for (final arrangedGroup in arranged) {
      final images = <LibraryImage>[];
      for (var index = 0; index < arrangedGroup.names.length; index++) {
        final name = arrangedGroup.names[index];
        if (count >= maxImages) {
          truncated = true;
          break;
        }
        count += 1;
        images.add(
          _orderedImage(
            sourceId: sourceId,
            storedName: name,
            listIndex: arrangedGroup.indexes[name] ?? index + 1,
            arranged: arrangedGroup,
            group: parts.$1,
            task: parts.$2,
            source: 'task-file',
            archiveEntry: name,
          ),
        );
      }
      if (images.isNotEmpty) {
        groups.add(
          LibraryGroup(
            id: '$sourceId:$directory:${arrangedGroup.label}',
            label: arrangedGroup.label,
            images: images,
          ),
        );
      }
      if (truncated) {
        break;
      }
    }
    if (truncated) {
      break;
    }
  }
  if (groups.isEmpty) {
    throw FormatException(_l.errVtvImagesMissing(groupNumber, taskNumber));
  }
  return LibrarySource(
    id: sourceId,
    kind: LibrarySourceKind.taskFile,
    label:
        '${groups.first.label.split(' / ').first} ${libraryBaseName(filePath)}',
    origin: filePath,
    groups: groups,
    zipCatalog: catalog,
    truncated: truncated,
  );
}

ZipCatalog readZipCatalog(String filePath) {
  final file = File(filePath);
  if (!file.existsSync()) {
    throw FormatException(_l.errTaskMissing);
  }
  final length = file.lengthSync();
  if (length < 22) {
    throw FormatException(_l.errTaskRead);
  }
  final handle = file.openSync();
  try {
    final tailSize = length < 22 + 65535 ? length : 22 + 65535;
    final tail = _readAt(handle, length - tailSize, tailSize);
    final eocd = _findEocd(tail, length - tailSize, length);
    if (eocd < 0) {
      throw FormatException(_l.errTaskRead);
    }
    final entryCount = _u16(tail, eocd + 10);
    var cdSize = _u32(tail, eocd + 12);
    var cdOffset = _u32(tail, eocd + 16);
    if (entryCount == 0xFFFF ||
        cdSize == 0xFFFFFFFF ||
        cdOffset == 0xFFFFFFFF) {
      final located = _readZip64(handle, length - tailSize + eocd);
      cdSize = located.size;
      cdOffset = located.offset;
    }
    if (cdSize < 0 || cdOffset < 0 || cdOffset > length) {
      throw FormatException(_l.errTaskRead);
    }
    if (cdSize > 32 * 1024 * 1024) {
      throw FormatException(_l.errTaskCatalogTooBig);
    }
    final directory = _readAt(handle, cdOffset, cdSize);
    final entries = _parseCentralDirectory(directory);
    return ZipCatalog(filePath: filePath, entries: entries);
  } on FormatException {
    rethrow;
  } on FileSystemException catch (error) {
    throw FormatException(
      error.message.isEmpty ? _l.errTaskRead : error.message,
    );
  } finally {
    handle.closeSync();
  }
}

Uint8List readZipEntry(String filePath, ZipEntry entry) {
  if (entry.encrypted) {
    throw FormatException(_l.errEncryptedImage);
  }
  if (entry.uncompressedSize > maxZipEntryBytes ||
      entry.compressedSize > maxZipEntryBytes) {
    throw FormatException(_l.errImageTooLarge);
  }
  if (entry.method != 0 && entry.method != 8) {
    throw FormatException(_l.errUnsupportedCompression);
  }
  final handle = File(filePath).openSync();
  try {
    final header = _readAt(handle, entry.localHeaderOffset, 30);
    if (_u32(header, 0) != 0x04034b50) {
      throw FormatException(_l.errTaskImageMissing);
    }
    final nameLength = _u16(header, 26);
    final extraLength = _u16(header, 28);
    final dataOffset = entry.localHeaderOffset + 30 + nameLength + extraLength;
    final compressed = _readAt(handle, dataOffset, entry.compressedSize);
    if (entry.method == 0) {
      return compressed;
    }
    try {
      return Inflate(
        compressed,
        uncompressedSize: entry.uncompressedSize,
        throwOnError: true,
      ).getBytes();
    } on ArchiveException {
      throw FormatException(_l.errExtractImage);
    }
  } finally {
    handle.closeSync();
  }
}

Uint8List readZipEntryBytes(ZipCatalog catalog, String entryName) {
  final entry = catalog.byName[entryName];
  if (entry == null) {
    throw FormatException(_l.errTaskImageMissing);
  }
  return readZipEntry(catalog.filePath, entry);
}

Future<Uint8List> extractZipImage(ZipCatalog catalog, String name) {
  final entry = catalog.byName[name];
  if (entry == null) throw FormatException(_l.errTaskImageMissing);
  final path = catalog.filePath;
  return Isolate.run(() => readZipEntry(path, entry));
}

/// ZIP 展開・縮小デコード・PNG 化を 1 回の Isolate で完結させる（UI スレッドを塞がない）。
Future<Uint8List> zipThumbnailPng({
  required ZipCatalog catalog,
  required String name,
  required int size,
}) {
  final entry = catalog.byName[name];
  if (entry == null) throw FormatException(_l.errTaskImageMissing);
  final path = catalog.filePath;
  final target = size < 1 ? 1 : size;
  return Isolate.run(() async {
    final bytes = readZipEntry(path, entry);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        if (width <= target && height <= target) {
          return const ui.TargetImageSize();
        }
        return width >= height
            ? ui.TargetImageSize(width: target)
            : ui.TargetImageSize(height: target);
      },
    );
    try {
      final frame = await codec.getNextFrame();
      try {
        final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw const FormatException('Invalid image');
        return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  });
}

Future<String> materializeZipImage(Directory assets, ZipCatalog catalog, String name) {
  final entry = catalog.byName[name];
  if (entry == null) throw FormatException(_l.errTaskImageMissing);
  final path = catalog.filePath;
  final root = assets.path;
  return Isolate.run(() async {
    final bytes = readZipEntry(path, entry);
    final signature = jsonEncode([File(path).absolute.path, name]);
    final key = '${getCrc32(utf8.encode(signature))}-${getCrc32(bytes)}-${bytes.length}';
    final directory = await Directory(root).create(recursive: true);
    final filename = libraryBaseName(name).split(RegExp(r'[\\/]')).last.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    final staging = await directory.createTemp('.import-');
    try {
      final staged = File('${staging.path}/image-$filename');
      await staged.writeAsBytes(bytes, flush: true);
      await File('${staging.path}/source.json').writeAsString(signature);
      for (var index = 0; ; index++) {
        final folder = Directory('${directory.path}/$key-$index');
        final existing = File('${folder.path}/image-$filename');
        if (!await folder.exists()) {
          try {
            await staging.rename(folder.path);
            return existing.path;
          } on FileSystemException {
            if (!await folder.exists()) rethrow;
          }
        }
        final identity = File('${folder.path}/source.json');
        if (await identity.exists() && await identity.readAsString() == signature &&
            await existing.exists() && await existing.length() == bytes.length) {
          final previous = await existing.readAsBytes();
          var identical = true;
          for (var i = 0; i < bytes.length; i++) {
            if (previous[i] != bytes[i]) {
              identical = false;
              break;
            }
          }
          if (identical) return existing.path;
        }
      }
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  });
}

Future<String> writeTempLibraryImage({
  required Directory directory,
  required String fileName,
  required int index,
  required Uint8List bytes,
}) async {
  final safe = fileName.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
  final file = File('${directory.path}${Platform.pathSeparator}${index}_$safe');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

(String, String) _groupAndTask(String label) {
  final slash = label.indexOf('/');
  if (slash <= 0) {
    return (label, '');
  }
  final task = label.substring(slash + 1).split('/').first;
  return (label.substring(0, slash), task);
}

LibraryImage _orderedImage({
  required String sourceId,
  required String storedName,
  required int listIndex,
  required NamedGroup arranged,
  required String group,
  required String task,
  required String source,
  String? filePath,
  String? archiveEntry,
}) {
  return LibraryImage(
    id: '$sourceId:$storedName',
    name: libraryBaseName(storedName),
    sourceId: sourceId,
    filePath: filePath,
    archiveEntry: archiveEntry,
    group: group,
    task: task,
    listName: arranged.listName,
    listComment: arranged.listComment,
    listIndex: listIndex,
    note: arranged.notes[storedName] ?? '',
    source: source,
  );
}

({List<LibraryGroup> groups, bool truncated}) _groupsFromNames({
  required String sourceId,
  required List<NamedGroup> arranged,
  required int maxImages,
  required String Function(String name) fileForName,
  String group = '',
  String task = '',
  String source = '',
}) {
  final groups = <LibraryGroup>[];
  var count = 0;
  var truncated = false;
  for (final arrangedGroup in arranged) {
    final images = <LibraryImage>[];
    for (var index = 0; index < arrangedGroup.names.length; index++) {
      final name = arrangedGroup.names[index];
      if (count >= maxImages) {
        truncated = true;
        break;
      }
      count += 1;
      final filePath = fileForName(name);
      images.add(
        _orderedImage(
          sourceId: sourceId,
          storedName: name,
          listIndex: arrangedGroup.indexes[name] ?? index + 1,
          arranged: arrangedGroup,
          group: group,
          task: task,
          source: source,
          filePath: filePath,
        ),
      );
    }
    if (images.isNotEmpty) {
      groups.add(
        LibraryGroup(
          id: '$sourceId:${arrangedGroup.label}:$count',
          label: arrangedGroup.label,
          images: images,
        ),
      );
    }
    if (truncated) {
      break;
    }
  }
  return (groups: groups, truncated: truncated);
}

/// 全角の英数字を半角にする。グループ番号とタスク番号の照合に使う。
String foldTaskToken(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.runes) {
    if (rune == 0x3000) continue;
    if (rune >= 0xFF01 && rune <= 0xFF5E) {
      buffer.writeCharCode(rune - 0xFEE0);
      continue;
    }
    buffer.writeCharCode(rune);
  }
  return buffer.toString().trim();
}

/// 入力欄に残す番号。全角数字は半角にし、数字以外は捨てる。
String taskNumberFieldText(String raw) {
  final buffer = StringBuffer();
  for (final rune in foldTaskToken(raw).runes) {
    if (rune >= 0x30 && rune <= 0x39) buffer.writeCharCode(rune);
  }
  return buffer.toString();
}

Directory? _matchNumberedDirectory(
  Directory parent,
  String number, {
  required String prefix,
}) {
  final folded = foldTaskToken(number);
  final wanted = int.tryParse(folded);
  if (wanted == null && folded.isEmpty) {
    return null;
  }
  for (final child in _childDirs(parent)) {
    final name = libraryBaseName(child.path);
    if (wanted != null) {
      final body = prefix.isEmpty
          ? name
          : (name.toLowerCase().startsWith(prefix.toLowerCase())
                ? name.substring(prefix.length)
                : null);
      if (body != null && int.tryParse(body) == wanted) {
        return child;
      }
    }
    if (name.toLowerCase() == '$prefix$folded'.toLowerCase()) {
      return child;
    }
  }
  return null;
}

bool _entryInTask(String name, String groupNumber, String taskNumber) {
  final label = taskGroupLabel(name);
  final slash = label.indexOf('/');
  if (slash <= 0) {
    return false;
  }
  final group = label.substring(0, slash);
  final task = label.substring(slash + 1).split('/').first;
  return _sameTaskNumber(group, groupNumber) &&
      _sameTaskNumber(task, taskNumber);
}

bool _sameTaskNumber(String left, String right) {
  final a = _taskInt(left);
  final b = _taskInt(right);
  if (a != null && b != null) {
    return a == b;
  }
  return left.trim().toLowerCase() == right.trim().toLowerCase();
}

int? _taskInt(String raw) {
  final text = foldTaskToken(raw).replaceFirst(
    RegExp(r'^g', caseSensitive: false),
    '',
  );
  if (text.isEmpty) {
    return null;
  }
  return int.tryParse(text);
}

List<String> _orderByRefs(List<String> names, List<String> refs) {
  final byLower = {
    for (final name in names) libraryBaseName(name).toLowerCase(): name,
  };
  final ordered = <String>[];
  final used = <String>{};
  for (final ref in refs) {
    final match = byLower[libraryBaseName(ref).toLowerCase()];
    if (match != null && used.add(match)) {
      ordered.add(match);
    }
  }
  final rest = [
    for (final name in names)
      if (!used.contains(name)) name,
  ];
  return [...ordered, ..._sortNames(rest)];
}

Map<String, int> _fileOrderIndexes(List<String> names, List<String> refs) {
  final byLower = {
    for (final name in names) libraryBaseName(name).toLowerCase(): name,
  };
  final indexes = <String, int>{};
  for (var index = 0; index < refs.length; index++) {
    final match = byLower[libraryBaseName(refs[index]).toLowerCase()];
    if (match != null) {
      indexes[match] = index + 1;
    }
  }
  var next = refs.length + 1;
  for (final name in _sortNames(names)) {
    indexes.putIfAbsent(name, () => next++);
  }
  return indexes;
}

Map<String, int> _positionalIndexes(List<String> names) {
  return {
    for (var index = 0; index < names.length; index++) names[index]: index + 1,
  };
}

List<String> _sortNames(List<String> names) {
  final sorted = [...names]
    ..sort(
      (a, b) => libraryBaseName(
        a,
      ).toLowerCase().compareTo(libraryBaseName(b).toLowerCase()),
    );
  return sorted;
}

String _decodeTaskText(List<int> bytes) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  if (data.length >= 3 &&
      data[0] == 0xEF &&
      data[1] == 0xBB &&
      data[2] == 0xBF) {
    return utf8.decode(data.sublist(3), allowMalformed: true);
  }
  return utf8.decode(data, allowMalformed: true);
}

bool _isTaskRoot(Directory dir) {
  try {
    return dir.listSync(followLinks: false).whereType<Directory>().any((child) {
      return RegExp(
        r'^g\d+$',
        caseSensitive: false,
      ).hasMatch(libraryBaseName(child.path));
    });
  } on FileSystemException {
    return false;
  }
}

List<Directory> _childDirs(Directory dir) {
  try {
    return dir.listSync(followLinks: false).whereType<Directory>().toList();
  } on FileSystemException {
    return const [];
  }
}

Future<List<File>> _imageFilesIn(Directory dir) async {
  final files = <File>[];
  try {
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && isLibraryImagePath(entity.path)) {
        files.add(entity);
      }
    }
  } on FileSystemException {
    return const [];
  }
  files.sort(
    (a, b) => libraryBaseName(
      a.path,
    ).toLowerCase().compareTo(libraryBaseName(b.path).toLowerCase()),
  );
  return files;
}

Future<List<TaskReference>> _txtReferences(Directory dir) async {
  final txts = <File>[];
  try {
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File && entity.path.toLowerCase().endsWith('.txt')) {
        txts.add(entity);
      }
    }
  } on FileSystemException {
    return const [];
  }
  txts.sort(
    (a, b) => libraryBaseName(
      a.path,
    ).toLowerCase().compareTo(libraryBaseName(b.path).toLowerCase()),
  );
  final references = <TaskReference>[];
  for (final txt in txts) {
    Uint8List bytes;
    try {
      bytes = await txt.readAsBytes();
    } on FileSystemException {
      continue;
    }
    if (bytes.length > 1024 * 1024) {
      continue;
    }
    final stem = libraryBaseName(txt.path);
    final dot = stem.lastIndexOf('.');
    final listName = dot > 0 ? stem.substring(0, dot) : stem;
    final parsed = parseTaskListText(bytes, listName: listName);
    if (parsed.refs.isEmpty) {
      continue;
    }
    references.add(parsed);
  }
  return references;
}

Future<bool> _walkImages(
  Directory dir,
  int depth,
  bool Function(File file) onFile,
) async {
  if (depth > 8) {
    return true;
  }
  final List<FileSystemEntity> children;
  try {
    children = await dir.list(followLinks: false).toList();
  } on FileSystemException {
    return true;
  }
  children.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
  for (final entity in children) {
    if (entity is File && isLibraryImagePath(entity.path)) {
      if (!onFile(entity)) {
        return false;
      }
    }
  }
  for (final entity in children) {
    if (entity is Directory) {
      final keepGoing = await _walkImages(entity, depth + 1, onFile);
      if (!keepGoing) {
        return false;
      }
    }
  }
  return true;
}

String _relativeDir(String root, String filePath) {
  final rootNorm = root.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  final fileNorm = filePath.replaceAll('\\', '/');
  final slash = fileNorm.lastIndexOf('/');
  final parent = slash < 0 ? '' : fileNorm.substring(0, slash);
  if (parent.toLowerCase() == rootNorm.toLowerCase()) {
    return '';
  }
  final prefix = '${rootNorm.toLowerCase()}/';
  if (parent.toLowerCase().startsWith(prefix)) {
    return parent.substring(rootNorm.length + 1);
  }
  return '';
}

String _entryDir(String name) {
  final normalized = name.replaceAll('\\', '/');
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? '' : normalized.substring(0, slash);
}

String _join(String directory, String name) {
  if (directory.endsWith(Platform.pathSeparator)) {
    return '$directory$name';
  }
  return '$directory${Platform.pathSeparator}$name';
}

int _findEocd(Uint8List tail, int tailOffset, int fileLength) {
  for (var offset = tail.length - 22; offset >= 0; offset -= 1) {
    if (_u32(tail, offset) != 0x06054b50) {
      continue;
    }
    final commentLength = _u16(tail, offset + 20);
    if (tailOffset + offset + 22 + commentLength == fileLength) {
      return offset;
    }
  }
  return -1;
}

({int count, int size, int offset}) _readZip64(
  RandomAccessFile handle,
  int eocdOffset,
) {
  if (eocdOffset < 20) {
    throw FormatException(_l.errTaskUnsupported);
  }
  final locator = _readAt(handle, eocdOffset - 20, 20);
  if (_u32(locator, 0) != 0x07064b50) {
    throw FormatException(_l.errTaskUnsupported);
  }
  final zip64Offset = _u64(locator, 8);
  final record = _readAt(handle, zip64Offset, 56);
  if (_u32(record, 0) != 0x06064b50) {
    throw FormatException(_l.errTaskUnsupported);
  }
  final count = _u64(record, 32);
  final size = _u64(record, 40);
  final offset = _u64(record, 48);
  return (count: count, size: size, offset: offset);
}

List<ZipEntry> _parseCentralDirectory(Uint8List directory) {
  final entries = <ZipEntry>[];
  var cursor = 0;
  while (cursor + 46 <= directory.length && entries.length < 200000) {
    if (_u32(directory, cursor) != 0x02014b50) {
      break;
    }
    final flags = _u16(directory, cursor + 8);
    final method = _u16(directory, cursor + 10);
    var compressedSize = _u32(directory, cursor + 20);
    var uncompressedSize = _u32(directory, cursor + 24);
    final nameLength = _u16(directory, cursor + 28);
    final extraLength = _u16(directory, cursor + 30);
    final commentLength = _u16(directory, cursor + 32);
    var localHeaderOffset = _u32(directory, cursor + 42);
    final nameStart = cursor + 46;
    final extraStart = nameStart + nameLength;
    final next = extraStart + extraLength + commentLength;
    if (next > directory.length) {
      throw FormatException(_l.errTaskRead);
    }
    final extra = Uint8List.sublistView(
      directory,
      extraStart,
      extraStart + extraLength,
    );
    final zip64 = _zip64Sizes(
      extra,
      compressedSize: compressedSize,
      uncompressedSize: uncompressedSize,
      localHeaderOffset: localHeaderOffset,
    );
    compressedSize = zip64.compressedSize;
    uncompressedSize = zip64.uncompressedSize;
    localHeaderOffset = zip64.localHeaderOffset;
    final name = _zipName(
      Uint8List.sublistView(directory, nameStart, nameStart + nameLength),
      flags,
    ).replaceAll('\\', '/');
    if (name.isNotEmpty && !name.endsWith('/')) {
      entries.add(
        ZipEntry(
          name: name.startsWith('/') ? name.substring(1) : name,
          method: method,
          compressedSize: compressedSize,
          uncompressedSize: uncompressedSize,
          localHeaderOffset: localHeaderOffset,
          encrypted: flags & 0x1 != 0,
        ),
      );
    }
    cursor = next;
  }
  return entries;
}

({int compressedSize, int uncompressedSize, int localHeaderOffset}) _zip64Sizes(
  Uint8List extra, {
  required int compressedSize,
  required int uncompressedSize,
  required int localHeaderOffset,
}) {
  var compressed = compressedSize;
  var uncompressed = uncompressedSize;
  var offset = localHeaderOffset;
  var at = 0;
  while (at + 4 <= extra.length) {
    final id = _u16(extra, at);
    final size = _u16(extra, at + 2);
    final start = at + 4;
    if (start + size > extra.length) {
      break;
    }
    if (id == 1) {
      var position = start;
      if (uncompressed == 0xFFFFFFFF && position + 8 <= start + size) {
        uncompressed = _u64(extra, position);
        position += 8;
      }
      if (compressed == 0xFFFFFFFF && position + 8 <= start + size) {
        compressed = _u64(extra, position);
        position += 8;
      }
      if (offset == 0xFFFFFFFF && position + 8 <= start + size) {
        offset = _u64(extra, position);
      }
    }
    at = start + size;
  }
  return (
    compressedSize: compressed,
    uncompressedSize: uncompressed,
    localHeaderOffset: offset,
  );
}

String _zipName(Uint8List nameBytes, int flags) {
  if (flags & 0x800 != 0) {
    return utf8.decode(nameBytes, allowMalformed: true);
  }
  try {
    return utf8.decode(nameBytes);
  } on FormatException {
    return latin1.decode(nameBytes);
  }
}

Uint8List _readAt(RandomAccessFile handle, int offset, int length) {
  if (offset < 0 || length < 0) {
    throw FormatException(_l.errTaskRead);
  }
  if (length == 0) {
    return Uint8List(0);
  }
  handle.setPositionSync(offset);
  final bytes = handle.readSync(length);
  if (bytes.length != length) {
    throw FormatException(_l.errTaskTruncated);
  }
  return bytes;
}

int _u16(Uint8List bytes, int offset) {
  return bytes[offset] | (bytes[offset + 1] << 8);
}

int _u32(Uint8List bytes, int offset) {
  return (bytes[offset] |
          (bytes[offset + 1] << 8) |
          (bytes[offset + 2] << 16) |
          (bytes[offset + 3] << 24)) &
      0xFFFFFFFF;
}

int _u64(Uint8List bytes, int offset) {
  return _u32(bytes, offset) + (_u32(bytes, offset + 4) << 32);
}
