import 'package:smart_report_preview/image_library.dart';

Map<String, Object?> encodeLibrary(
  Iterable<LibrarySource> sources, {
  String? Function(LibraryImage image)? importedPath,
}) {
  return {
    'version': 1,
    'sources': [
      for (final source in sources)
        {
          'id': source.id,
          'kind': source.kind.name,
          'label': source.label,
          'origin': source.origin,
          if (source.zipCatalog != null) 'zipPath': source.zipCatalog!.filePath,
          if (source.zipPath != null && source.zipCatalog == null)
            'zipPath': source.zipPath,
          if (source.truncated) 'truncated': true,
          'groups': [
            for (final group in source.groups)
              {
                'id': group.id,
                'label': group.label,
                'images': [
                  for (final image in group.images)
                    _encodeImage(image, importedPath?.call(image)),
                ],
              },
          ],
        },
    ],
  };
}

Map<String, Object?> _encodeImage(LibraryImage image, String? imported) {
  final extracted = imported ?? image.importedPath;
  return {
    'id': image.id,
    'name': image.name,
    if (image.assetId != null) 'assetId': image.assetId,
    if (image.filePath != null) 'filePath': image.filePath,
    if (image.archiveEntry != null) 'archiveEntry': image.archiveEntry,
    if (extracted != null) 'importedPath': extracted,
    if (image.group.isNotEmpty) 'group': image.group,
    if (image.task.isNotEmpty) 'task': image.task,
    if (image.listName.isNotEmpty) 'listName': image.listName,
    if (image.listComment != null) 'listComment': image.listComment,
    if (image.listIndex != null) 'listIndex': image.listIndex,
    if (image.note.isNotEmpty) 'note': image.note,
    if (image.source.isNotEmpty) 'source': image.source,
    if (!image.included) 'included': false,
  };
}

List<LibrarySource> decodeLibrary(
  Map data,
  String directory, {
  Iterable<LibrarySource> existing = const [],
}) {
  final catalogs = <String, ZipCatalog>{
    for (final source in existing)
      if (source.zipCatalog != null)
        source.zipCatalog!.filePath: source.zipCatalog!,
  };
  final failed = <String>{};
  String? path(Object? value) {
    if (value == null) return null;
    return resolveLibraryPath(value.toString(), directory);
  }

  final result = <LibrarySource>[];
  for (final raw in (data['sources'] as List).cast<Map>()) {
    final id = raw['id'].toString();
    final zipPath = path(raw['zipPath']);
    ZipCatalog? catalog;
    if (zipPath != null) {
      catalog = catalogs[zipPath];
      if (catalog == null && !failed.contains(zipPath)) {
        try {
          catalog = readZipCatalog(zipPath);
          catalogs[zipPath] = catalog;
        } on Object {
          // 元の圧縮ファイルがなくても、一覧の記録は残す。
          failed.add(zipPath);
        }
      }
    }
    final kind = LibrarySourceKind.values.firstWhere(
      (item) => item.name == raw['kind'],
    );
    final origin = raw['origin']?.toString() ?? '';
    result.add(
      LibrarySource(
        id: id,
        kind: kind,
        label: raw['label']?.toString() ?? '',
        origin: kind == LibrarySourceKind.files || origin.isEmpty
            ? origin
            : resolveLibraryPath(origin, directory),
        zipCatalog: catalog,
        zipPath: zipPath,
        truncated: raw['truncated'] == true,
        groups: [
          for (final group in (raw['groups'] as List).cast<Map>())
            LibraryGroup(
              id: group['id'].toString(),
              label: group['label'].toString(),
              images: [
                for (final image in (group['images'] as List).cast<Map>())
                  LibraryImage(
                    id: image['id'].toString(),
                    name: image['name'].toString(),
                    sourceId: id,
                    assetId: image['assetId']?.toString(),
                    filePath: path(image['filePath']),
                    archiveEntry: image['archiveEntry']?.toString(),
                    importedPath: path(image['importedPath']),
                    group: image['group']?.toString() ?? '',
                    task: image['task']?.toString() ?? '',
                    listName: image['listName']?.toString() ?? '',
                    listComment: image['listComment']?.toString(),
                    listIndex: (image['listIndex'] as num?)?.toInt(),
                    note: image['note']?.toString() ?? '',
                    source: image['source']?.toString() ?? '',
                    included: image['included'] != false,
                  ),
              ],
            ),
        ],
      ),
    );
  }
  return result;
}
