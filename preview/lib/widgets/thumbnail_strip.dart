import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/l10n/labels.dart';
import 'package:smart_report_preview/roi_persist.dart' show parseReportPages;
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/export_issue_list.dart';
import 'package:smart_report_preview/widgets/rebuild_cache.dart';

class SlideSummary {
  SlideSummary({
    required this.id,
    required this.name,
    required this.title,
    this.sourceNames = '',
    this.kind = 'auto',
  });

  final String id;
  final String name;
  final String title;
  final String sourceNames;

  /// `auto`（展開で作るページ）、`manual`（手で足したページ）、`section`（区切り）。
  final String kind;
}

/// 縮小図の 1 要素。座標はスライドの pt。
class ThumbElement {
  ThumbElement({required this.kind, required this.rect, this.assetPath, this.crop});

  final String kind;
  final Rect rect;
  final String? assetPath;

  /// 画像の切り出し。0〜1 の割合。
  final Rect? crop;
}

class SlideThumb {
  SlideThumb({required this.width, required this.height, required this.elements});

  final double width;
  final double height;
  final List<ThumbElement> elements;

  static Map<String, SlideThumb> parseAll(List<Map<String, dynamic>> raw) {
    Rect? rect(Object? value) {
      if (value is! Map) return null;
      double read(String key) => (value[key] as num?)?.toDouble() ?? 0;
      return Rect.fromLTWH(read('x'), read('y'), read('width'), read('height'));
    }

    return {
      for (final item in raw)
        if (item['slideId'] is String)
          item['slideId'] as String: SlideThumb(
            width: (item['slideWidthPt'] as num?)?.toDouble() ?? 960,
            height: (item['slideHeightPt'] as num?)?.toDouble() ?? 540,
            elements: [
              for (final element in (item['elements'] as List? ?? const []).whereType<Map>())
                if (rect(element['rect']) != null)
                  ThumbElement(
                    kind: '${element['kind']}',
                    rect: rect(element['rect'])!,
                    assetPath: element['assetPath'] as String?,
                    crop: rect(element['crop']),
                  ),
            ],
          ),
    };
  }
}

enum SlideMenuAction { up, down, duplicate, addEmpty, addSection, delete }

/// 左側のサムネイルタイムライン。スライド順と選択、並べ替えなどのページ操作を扱う。
class ThumbnailStrip extends StatefulWidget {
  const ThumbnailStrip({super.key});

  @override
  State<ThumbnailStrip> createState() => _ThumbnailStripState();
}

class _ThumbnailStripState extends State<ThumbnailStrip> {
  Map<String, SlideThumb> _thumbs = const {};
  String? _loadedFor;
  int _generation = 0;
  String? _loadedProject;
  String? _parsedJson;
  List<SlideSummary> _parsedSlides = const [];

  List<SlideSummary> _slidesFor(String? json) {
    if (json == null) {
      _parsedJson = null;
      _parsedSlides = const [];
      return _parsedSlides;
    }
    if (!identical(json, _parsedJson) && json != _parsedJson) {
      _parsedSlides = List.unmodifiable(_parseSlides(json));
      _parsedJson = json;
    }
    return _parsedSlides;
  }

  bool _thumbnailsAvailable = false;

  bool _sameExceptActiveSlide(String? previous, String current) {
    if (previous == null) return false;
    try {
      final a = decodeProjectJson(previous);
      final b = decodeProjectJson(current);
      if (a is! Map || b is! Map || a.length != b.length) return false;
      for (final key in a.keys) {
        if (key == 'activeSlideId') {
          if (!b.containsKey(key)) return false;
          continue;
        }
        if (!b.containsKey(key) || !_sameJson(a[key], b[key])) return false;
      }
      return true;
    } on FormatException {
      return false;
    }
  }

  void _scheduleThumbnails(String? projectJson) {
    if (projectJson == null || projectJson == _loadedFor) return;
    final previous = _loadedFor;
    if (_thumbnailsAvailable && _sameExceptActiveSlide(previous, projectJson)) {
      // 表示ページの切替だけでは、各ページの縮小図は変わらない。
      _loadedFor = projectJson;
      return;
    }
    _loadedFor = projectJson;
    _thumbnailsAvailable = false;
    final generation = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _generation) return;
      final raw = await AppScope.serviceOf(context).loadThumbnails();
      if (!mounted || generation != _generation || raw == null) return;
      _thumbnailsAvailable = true;
      final next = SlideThumb.parseAll(raw);
      for (final entry in next.entries.toList()) {
        final old = _thumbs[entry.key];
        if (old != null && _sameThumb(old, entry.value)) {
          next[entry.key] = old;
        }
      }
      setState(() => _thumbs = next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final l10n = AppLocalizations.of(context);
    final slides = _slidesFor(state.projectJson);
    if (_loadedProject != state.projectPath ||
        (state.projectJson == null && _loadedFor != null)) {
      _loadedProject = state.projectPath;
      _loadedFor = null;
      _thumbs = const {};
      _thumbnailsAvailable = false;
      _generation++;
    }
    if (slides.length > 1 || slides.any((slide) => slide.kind != 'auto')) {
      _scheduleThumbnails(state.projectJson);
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.view_carousel_outlined, size: 18),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l10n.slides,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (state.issueTotal > 0) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: ActionChip(
                        key: const Key('timeline-issue-summary'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        avatar: const Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                        ),
                        label: Text(
                          l10n.timelineIssueSummary(state.issueTotal),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () => _openIssueDialog(context, state),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                Text(
                  l10n.imageCount(slides.length),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: slides.isEmpty
                  ? Center(
                      child: Text(
                        l10n.notExpanded,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : ReorderableListView.builder(
                      key: const Key('timeline-list'),
                      buildDefaultDragHandles: false,
                      itemCount: slides.length,
                      onReorderItem: (from, to) {
                        if (to == from) return;
                        AppScope.serviceOf(context).moveSlide(slides[from].id, to);
                      },
                      itemBuilder: (context, index) {
                        final slide = slides[index];
                        final selected =
                            slide.id == state.selectedSlideId ||
                            (state.selectedSlideId == null && index == 0);
                        return Padding(
                          key: ValueKey('timeline-item:${slide.id}'),
                          padding: const EdgeInsets.only(bottom: 6),
                          child: ReorderableDelayedDragStartListener(
                            index: index,
                            enabled: slides.length > 1,
                            child: _SlideTile(
                              index: index + 1,
                              slide: slide,
                              thumb: _thumbs[slide.id],
                              selected: selected,
                              issueCount: state.issueCountByPage[slide.id] ?? 0,
                              canMoveUp: index > 0,
                              canMoveDown: index < slides.length - 1,
                              canDelete: slides.length > 1,
                              onTap: () {
                                if (slides.length > 1) {
                                  AppScope.serviceOf(context).activateSlide(slide.id);
                                }
                              },
                              onAction: (action) => _run(context, action, slide, index),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openIssueDialog(BuildContext context, AppState state) async {
    final issues = [
      for (final raw in state.exportIssues) ExportIssue.fromJson(raw),
    ];
    if (issues.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final service = AppScope.serviceOf(context);
    final pages = state.projectJson == null
        ? const <dynamic>[]
        : parseReportPages(state.projectJson!).pages;
    ExportIssue? picked;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.timelineIssueCount(issues.length)),
        content: SizedBox(
          width: 420,
          child: ExportIssueList(
            issues: issues,
            onSelect: (issue) {
              picked = issue;
              Navigator.pop(dialogContext);
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
    final issue = picked;
    if (issue == null || !context.mounted) return;
    final page = issue.page;
    if (page > 0 && page <= pages.length) {
      final id = pages[page - 1].id;
      if (pages.length > 1) await service.activateSlide(id);
      if (context.mounted) {
        AppScope.stateOf(context).selectFrame(issue.elementId);
      }
    }
  }

  Future<void> _run(
    BuildContext context,
    SlideMenuAction action,
    SlideSummary slide,
    int index,
  ) async {
    final service = AppScope.serviceOf(context);
    switch (action) {
      case SlideMenuAction.up:
        await service.moveSlide(slide.id, index - 1);
      case SlideMenuAction.down:
        await service.moveSlide(slide.id, index + 1);
      case SlideMenuAction.duplicate:
        await service.duplicateSlide(slide.id);
      case SlideMenuAction.addEmpty:
        await service.addSlideAfter(slide.id, 'manual');
      case SlideMenuAction.addSection:
        await service.addSlideAfter(slide.id, 'section');
      case SlideMenuAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) {
            final labels = AppLocalizations.of(context);
            return AlertDialog(
              title: Text(labels.deletePageTitle),
              content: Text(labels.deletePageBody(index + 1)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(labels.cancel),
                ),
                FilledButton(
                  key: const Key('timeline-delete-confirm'),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(labels.deleteAction),
                ),
              ],
            );
          },
        );
        if (confirmed == true) await service.removeSlide(slide.id);
    }
  }

  List<SlideSummary> _parseSlides(String? json) {
    if (json == null) return const [];
    try {
      final decoded = decodeProjectJson(json);
      if (decoded is! Map) return const [];
      final assets = decoded['assets'];
      final names = <String, String>{
        if (assets is List)
          for (final asset in assets.whereType<Map>())
            if (asset['path'] is String)
              '${asset['id']}': (asset['path'] as String).replaceAll('\\', '/').split('/').last,
      };
      String sourceNames(Object? slide) {
        if (slide is! Map || slide['bindings'] is! List) return '';
        return (slide['bindings'] as List).whereType<Map>()
            .map((binding) => names[binding['assetId']])
            .whereType<String>().toSet().join(', ');
      }
      final slides = decoded['slides'];
      if (slides is List && slides.isNotEmpty) {
        return [
          for (final raw in slides)
            if (raw is Map)
              SlideSummary(
                id: '${raw['id']}',
                sourceNames: sourceNames(raw['slide']),
                name: '${raw['name']}',
                title: '${(raw['slide'] as Map?)?['title'] ?? ''}',
                kind: raw['kind'] is String ? raw['kind'] as String : 'auto',
              ),
        ];
      }
      final single = decoded['slide'];
      if (single is Map) {
        return [
          SlideSummary(
            id: '${single['id']}',
            sourceNames: sourceNames(single),
            name: 'スライド1',
            title: '${single['title'] ?? ''}',
          ),
        ];
      }
    } on FormatException {
      return const [];
    }
    return const [];
  }
}

class _SlideTile extends StatelessWidget {
  const _SlideTile({
    required this.index,
    required this.slide,
    required this.thumb,
    required this.selected,
    required this.issueCount,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.canDelete,
    required this.onTap,
    required this.onAction,
  });

  final int index;
  final SlideSummary slide;
  final SlideThumb? thumb;
  final bool selected;
  final int issueCount;
  final bool canMoveUp;
  final bool canMoveDown;
  final bool canDelete;
  final VoidCallback onTap;
  final ValueChanged<SlideMenuAction> onAction;

  List<PopupMenuEntry<SlideMenuAction>> _items(AppLocalizations l10n) => [
        PopupMenuItem(
          value: SlideMenuAction.up,
          enabled: canMoveUp,
          child: Text(l10n.slideMenuMoveUp),
        ),
        PopupMenuItem(
          value: SlideMenuAction.down,
          enabled: canMoveDown,
          child: Text(l10n.slideMenuMoveDown),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          key: Key('timeline-duplicate:${slide.id}'),
          value: SlideMenuAction.duplicate,
          enabled: slide.kind != 'section',
          child: Text(l10n.slideMenuDuplicate),
        ),
        PopupMenuItem(
          key: Key('timeline-add-empty:${slide.id}'),
          value: SlideMenuAction.addEmpty,
          child: Text(l10n.slideMenuAddEmptyAfter),
        ),
        PopupMenuItem(
          key: Key('timeline-add-section:${slide.id}'),
          value: SlideMenuAction.addSection,
          child: Text(l10n.slideMenuAddSectionAfter),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          key: Key('timeline-delete:${slide.id}'),
          value: SlideMenuAction.delete,
          enabled: canDelete,
          child: Text(l10n.deleteAction),
        ),
      ];

  Future<void> _openMenuAt(BuildContext context, Offset position) async {
    final l10n = AppLocalizations.of(context);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final action = await showMenu<SlideMenuAction>(
      context: context,
      position: RelativeRect.fromRect(position & const Size(1, 1), Offset.zero & overlay.size),
      items: _items(l10n),
    );
    if (action != null) onAction(action);
  }

  @override
  Widget build(BuildContext context) {
    return RebuildCache<_SlideTile>(
      value: this,
      dependencies: [
        index,
        slide.id,
        slide.name,
        slide.title,
        slide.sourceNames,
        slide.kind,
        thumb,
        selected,
        issueCount,
        canMoveUp,
        canMoveDown,
        canDelete,
      ],
      builder: _buildTile,
    );
  }

  Widget _buildTile(BuildContext context, Latest<_SlideTile> latest) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final badge = switch (slide.kind) {
      'manual' => l10n.slideKindManual,
      'section' => l10n.slideKindSection,
      _ => null,
    };
    final titleText = slide.title.isEmpty
        ? localizeUiLabel(slide.name, l10n)
        : slide.title;
    var a11yLabel = l10n.timelineSlideA11y(index, titleText);
    if (issueCount > 0) {
      a11yLabel = '$a11yLabel. ${l10n.timelineIssueCount(issueCount)}';
    }
    return Semantics(
      label: a11yLabel,
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? scheme.primaryContainer.withValues(alpha: 0.5)
            : scheme.surface,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
        key: Key('timeline-tile:${slide.id}'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => latest.value.onTap(),
        onSecondaryTapDown: (details) => latest.value._openMenuAt(context, details.globalPosition),
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 2, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Column(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? scheme.primary : scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '$index',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: AppTheme.badgeSize,
                        color: selected ? Colors.white : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 8),
              if (thumb != null) ...[
                SizedBox(width: 72, child: _Thumbnail(thumb: thumb!, slideId: slide.id)),
                const SizedBox(width: 8),
              ],
              if (issueCount > 0) ...[
                Tooltip(
                  message: l10n.timelineIssueCount(issueCount),
                  child: Row(
                    key: Key('timeline-issue:${slide.id}'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: scheme.error,
                      ),
                      Text(
                        '$issueCount',
                        style: TextStyle(
                          fontSize: AppTheme.badgeSize,
                          fontWeight: FontWeight.w700,
                          color: scheme.error,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (badge != null)
                      Container(
                        key: Key('timeline-badge:${slide.id}'),
                        margin: const EdgeInsets.only(bottom: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: slide.kind == 'section'
                              ? scheme.tertiaryContainer
                              : scheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          badge,
                          style: const TextStyle(fontSize: AppTheme.badgeSize),
                        ),
                      ),
                    Tooltip(
                      message: slide.sourceNames.isEmpty
                          ? titleText
                          : '$titleText\n${slide.sourceNames}',
                      waitDuration: const Duration(milliseconds: 500),
                      child: Text(
                        titleText,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      slide.sourceNames.isEmpty ? slide.id : slide.sourceNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppTheme.badgeSize,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<SlideMenuAction>(
                key: Key('timeline-menu:${slide.id}'),
                tooltip: l10n.slideMenuActions,
                icon: const Icon(Icons.more_vert, size: 18),
                padding: EdgeInsets.zero,
                onSelected: (action) => latest.value.onAction(action),
                itemBuilder: (context) => latest.value._items(AppLocalizations.of(context)),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

/// ページの縮小図。画像は実画像、文字は灰色の帯で描く。
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.thumb, required this.slideId});

  final SlideThumb thumb;
  final String slideId;

  @override
  Widget build(BuildContext context) {
    final aspect = thumb.height <= 0 ? 16 / 9 : thumb.width / thumb.height;
    return AspectRatio(
      key: Key('timeline-thumb:$slideId'),
      aspectRatio: aspect,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppTheme.slideSurface,
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = constraints.maxWidth / (thumb.width <= 0 ? 1 : thumb.width);
            return ClipRect(
              child: Stack(
                children: [
                  for (final element in thumb.elements)
                    Positioned(
                      left: element.rect.left * scale,
                      top: element.rect.top * scale,
                      width: element.rect.width * scale,
                      height: element.rect.height * scale,
                      child: element.kind == 'image_frame' && element.assetPath != null
                          ? _ThumbImage(path: element.assetPath!, crop: element.crop)
                          : element.kind == 'text'
                              ? Container(color: Colors.grey.shade300)
                              : const SizedBox.shrink(),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ThumbImage extends StatelessWidget {
  const _ThumbImage({required this.path, required this.crop});

  final String path;
  final Rect? crop;

  @override
  Widget build(BuildContext context) {
    final crop = this.crop;
    final image = Image.file(
      File(path),
      fit: BoxFit.fill,
      cacheWidth: 160,
      errorBuilder: (_, _, _) => Container(color: Colors.grey.shade200),
    );
    if (crop == null || crop.width <= 0 || crop.height <= 0) {
      return SizedBox.expand(child: image);
    }
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fullWidth = constraints.maxWidth / crop.width;
          final fullHeight = constraints.maxHeight / crop.height;
          return OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: fullWidth,
            maxWidth: fullWidth,
            minHeight: fullHeight,
            maxHeight: fullHeight,
            child: Transform.translate(
              offset: Offset(-crop.left * fullWidth, -crop.top * fullHeight),
              child: SizedBox(width: fullWidth, height: fullHeight, child: image),
            ),
          );
        },
      ),
    );
  }
}

bool _sameThumb(SlideThumb a, SlideThumb b) {
  if (a.width != b.width ||
      a.height != b.height ||
      a.elements.length != b.elements.length) {
    return false;
  }
  for (var i = 0; i < a.elements.length; i++) {
    final x = a.elements[i];
    final y = b.elements[i];
    if (x.kind != y.kind ||
        x.rect != y.rect ||
        x.assetPath != y.assetPath ||
        x.crop != y.crop) {
      return false;
    }
  }
  return true;
}

bool _sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || !_sameJson(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
