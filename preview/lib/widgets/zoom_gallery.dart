import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';

/// 1 ページ分の拡大範囲。座標は拡大元画像に対する 0〜1。
class ZoomEntry {
  const ZoomEntry({
    required this.slideId,
    required this.page,
    required this.zoomId,
    required this.imagePath,
    required this.aspect,
    required this.rect,
    required this.custom,
    required this.stale,
  });

  final String slideId;
  final int page;
  final String zoomId;
  final String? imagePath;
  final double aspect;
  final Rect rect;
  final bool custom;
  final bool stale;
}

/// プロジェクトの JSON から、拡大枠ごとの全ページの拡大範囲を集める。
Map<String, List<ZoomEntry>> zoomEntriesFromProject(String? json, String? projectPath) {
  if (json == null) return const {};
  final Object? decoded;
  try {
    decoded = decodeProjectJson(json);
  } on FormatException {
    return const {};
  }
  if (decoded is! Map) return const {};
  final base = projectPath == null ? null : File(projectPath).parent.path;
  final assets = <String, Map>{
    for (final asset in (decoded['assets'] as List? ?? const []).whereType<Map>())
      '${asset['id']}': asset,
  };
  final rawSlides = decoded['slides'];
  final slides = <(String, Map)>[
    if (rawSlides is List && rawSlides.isNotEmpty)
      for (final raw in rawSlides.whereType<Map>())
        ('${raw['id']}', raw['slide'] as Map? ?? const {})
    else if (decoded['slide'] is Map)
      ('${(decoded['slide'] as Map)['id']}', decoded['slide'] as Map),
  ];
  final found = <String, List<ZoomEntry>>{};
  for (var index = 0; index < slides.length; index++) {
    final (slideId, slide) = slides[index];
    final bound = <String, String>{
      for (final binding in (slide['bindings'] as List? ?? const []).whereType<Map>())
        if (binding['assetId'] != null) '${binding['elementId']}': '${binding['assetId']}',
    };
    for (final roi in (slide['rois'] as List? ?? const []).whereType<Map>()) {
      final zoomId = roi['zoomElementId'];
      if (zoomId == null || roi['coordSpace'] == 'pixel') continue;
      final assetId = bound['${roi['sourceElementId']}'];
      final asset = assetId == null ? null : assets[assetId];
      final width = (asset?['widthPx'] as num?)?.toDouble() ?? 0;
      final height = (asset?['heightPx'] as num?)?.toDouble() ?? 0;
      final custom = roi['custom'] == true;
      final recorded = roi['sourceAssetId'];
      found.putIfAbsent('$zoomId', () => []).add(
        ZoomEntry(
          slideId: slideId,
          page: index + 1,
          zoomId: '$zoomId',
          imagePath: _resolve(asset?['path'] as String?, base),
          aspect: width > 0 && height > 0 ? width / height : 4 / 3,
          rect: Rect.fromLTWH(
            (roi['x'] as num).toDouble(),
            (roi['y'] as num).toDouble(),
            (roi['width'] as num).toDouble(),
            (roi['height'] as num).toDouble(),
          ),
          custom: custom,
          stale: custom && recorded != null && assetId != null && recorded != assetId,
        ),
      );
    }
  }
  return found;
}

String? _resolve(String? path, String? base) {
  if (path == null || path.isEmpty) return null;
  final normalized = path.replaceAll('/', Platform.pathSeparator);
  if (File(normalized).isAbsolute || base == null) return normalized;
  return '$base${Platform.pathSeparator}$normalized';
}

Future<void> showZoomGallery(BuildContext context) {
  // showDialog の builder は Navigator 配下のため、home 内の AppScope が届かない。
  final state = AppScope.stateOf(context);
  final service = AppScope.serviceOf(context);
  return showDialog<void>(
    context: context,
    builder: (_) => AppScope(
      state: state,
      service: service,
      child: const ZoomGalleryDialog(),
    ),
  );
}

/// 全ページの拡大範囲を並べ、ドラッグで合わせる。
class ZoomGalleryDialog extends StatefulWidget {
  const ZoomGalleryDialog({super.key});

  @override
  State<ZoomGalleryDialog> createState() => _ZoomGalleryDialogState();
}

class _ZoomGalleryDialogState extends State<ZoomGalleryDialog> {
  String? _zoomId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final l10n = AppLocalizations.of(context);
    final groups = zoomEntriesFromProject(state.projectJson, state.projectPath);
    final zoomId = groups.containsKey(_zoomId) ? _zoomId : (groups.keys.isEmpty ? null : groups.keys.first);
    final entries = zoomId == null ? const <ZoomEntry>[] : groups[zoomId]!;
    return AlertDialog(
      title: Text(l10n.zoomRegionsTitle),
      content: SizedBox(
        width: 960,
        height: 620,
        child: entries.isEmpty
            ? Center(
                child: Text(l10n.zoomRegionsEmpty),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (groups.length > 1)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final id in groups.keys)
                          ChoiceChip(
                            key: Key('zoom-gallery-frame:$id'),
                            label: Text(id),
                            selected: id == zoomId,
                            onSelected: (_) => setState(() => _zoomId = id),
                          ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.zoomRegionsHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GridView.extent(
                      maxCrossAxisExtent: 230,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.9,
                      children: [
                        for (final entry in entries)
                          ZoomTile(
                            key: Key('zoom-tile:${entry.slideId}:${entry.zoomId}'),
                            entry: entry,
                            enabled: !state.busy,
                            onCommit: (rect) => service.editSlide(
                              slideId: entry.slideId,
                              zoomRect: (entry.zoomId, rect.left, rect.top, rect.width, rect.height),
                              allSlides: false,
                            ),
                            onApplyAll: () => service.editSlide(
                              slideId: entry.slideId,
                              zoomRect: (
                                entry.zoomId,
                                entry.rect.left,
                                entry.rect.top,
                                entry.rect.width,
                                entry.rect.height,
                              ),
                              allSlides: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}

/// 1 ページの拡大元画像と範囲。ドラッグ中は手元で動かし、離したときに確定する。
class ZoomTile extends StatefulWidget {
  const ZoomTile({
    super.key,
    required this.entry,
    required this.enabled,
    required this.onCommit,
    required this.onApplyAll,
  });

  final ZoomEntry entry;
  final bool enabled;
  final Future<void> Function(Rect rect) onCommit;
  final Future<void> Function() onApplyAll;

  @override
  State<ZoomTile> createState() => _ZoomTileState();
}

class _ZoomTileState extends State<ZoomTile> {
  Rect? _draft;

  static const double _minSize = 0.02;

  Rect _clamp(Rect rect) {
    final width = rect.width.clamp(_minSize, 1.0);
    final height = rect.height.clamp(_minSize, 1.0);
    final left = rect.left.clamp(0.0, 1.0 - width);
    final top = rect.top.clamp(0.0, 1.0 - height);
    return Rect.fromLTWH(left, top, width, height);
  }

  Future<void> _commit() async {
    final draft = _draft;
    if (draft == null) return;
    await widget.onCommit(draft);
    if (mounted) setState(() => _draft = null);
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final rect = _draft ?? entry.rect;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('P. ${entry.page}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 6),
                if (entry.stale)
                  _Badge(label: l10n.zoomBadgeStale, color: scheme.error)
                else if (entry.custom)
                  _Badge(label: l10n.zoomBadgeCustom, color: scheme.primary),
                const Spacer(),
                TextButton(
                  key: Key('zoom-apply-all:${entry.slideId}'),
                  onPressed: widget.enabled ? () => widget.onApplyAll() : null,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  child: Text(
                    l10n.zoomApplyAllPages,
                    style: const TextStyle(fontSize: AppTheme.badgeSize),
                  ),
                ),
              ],
            ),
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: entry.aspect,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = constraints.biggest;
                      final box = Rect.fromLTWH(
                        rect.left * size.width,
                        rect.top * size.height,
                        rect.width * size.width,
                        rect.height * size.height,
                      );
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: entry.imagePath == null
                                ? ColoredBox(color: scheme.surfaceContainerHighest)
                                : Image.file(
                                    File(entry.imagePath!),
                                    fit: BoxFit.fill,
                                    cacheWidth: 320,
                                    errorBuilder: (_, _, _) =>
                                        ColoredBox(color: scheme.surfaceContainerHighest),
                                  ),
                          ),
                          Positioned.fromRect(
                            rect: box,
                            child: GestureDetector(
                              key: Key('zoom-region:${entry.slideId}'),
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: widget.enabled
                                  ? (details) => setState(() {
                                        _draft = _clamp(rect.shift(Offset(
                                          details.delta.dx / size.width,
                                          details.delta.dy / size.height,
                                        )));
                                      })
                                  : null,
                              onPanEnd: widget.enabled ? (_) => _commit() : null,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.red, width: 2),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: box.right - 7,
                            top: box.bottom - 7,
                            width: 14,
                            height: 14,
                            child: GestureDetector(
                              key: Key('zoom-resize:${entry.slideId}'),
                              behavior: HitTestBehavior.opaque,
                              onPanUpdate: widget.enabled
                                  ? (details) => setState(() {
                                        _draft = _clamp(Rect.fromLTWH(
                                          rect.left,
                                          rect.top,
                                          rect.width + details.delta.dx / size.width,
                                          rect.height + details.delta.dy / size.height,
                                        ));
                                      })
                                  : null,
                              onPanEnd: widget.enabled ? (_) => _commit() : null,
                              child: const DecoratedBox(
                                decoration: BoxDecoration(color: Colors.red),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(label, style: TextStyle(fontSize: AppTheme.badgeSize, color: color)),
    );
  }
}
