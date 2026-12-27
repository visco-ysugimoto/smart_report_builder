import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/ollama_filename.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show pickFolder, pickImageFiles, pickTaskFile;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/l10n/labels.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/disabled_reason.dart';
import 'package:smart_report_preview/widgets/notice_bar.dart';
import 'package:smart_report_preview/widgets/rebuild_cache.dart';
import 'package:smart_report_preview/widgets/workflow_guide.dart';

AppLocalizations get _l => AppLocale.current;

/// 画像一覧の広さ。広いときは「この画面でやること」の幅まで広げ、全画面はその作業領域を使う。
enum TraySpan { normal, wide, full }

final ValueNotifier<TraySpan> traySpan = ValueNotifier(TraySpan.normal);

/// 画像ソース一覧の枠の大きさ。0 = 小、1 = やや小、2 = 標準、3 = 大。
final ValueNotifier<int> trayThumbnailSize = ValueNotifier(2);

int trayThumbnailColumns(double width, int size) {
  final standard = (width / 108).floor().clamp(2, 12);
  switch (size) {
    case 0:
      return standard * 2;
    case 1:
      return standard + (standard + 1) ~/ 2;
    case 3:
      return (standard ~/ 2).clamp(1, 12);
    default:
      return standard;
  }
}

double sourceTrayWidth({required bool compact, required TraySpan span}) {
  final base = compact ? 220.0 : AppDims.sidebarWidth;
  if (span != TraySpan.wide) return base;
  return base + AppDims.guideWidth + AppDims.gutter;
}

/// 画像一覧と、その右に残す作業領域。広いときはガイドを畳み、全画面では一覧だけにする。
class ImageTrayLayout extends StatelessWidget {
  const ImageTrayLayout({
    super.key,
    required this.step,
    required this.scope,
    required this.trayKey,
    required this.beside,
    this.noticeStatus,
    this.noticeError,
    this.noticeErrorDetail,
    this.noticeBusy = false,
    this.onDismissNoticeError,
    this.onDismissNoticeStatus,
  });

  final WorkflowStep step;
  final String scope;
  final Key trayKey;
  final Widget beside;
  final String? noticeStatus;
  final String? noticeError;
  final String? noticeErrorDetail;
  final bool noticeBusy;
  final VoidCallback? onDismissNoticeError;
  final VoidCallback? onDismissNoticeStatus;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TraySpan>(
      valueListenable: traySpan,
      builder: (context, span, _) {
        final tray = SourceTray(
          key: trayKey,
          scope: scope,
          showTopNotice: span == TraySpan.full,
          noticeStatus: noticeStatus,
          noticeError: noticeError,
          noticeErrorDetail: noticeErrorDetail,
          noticeBusy: noticeBusy,
          onDismissNoticeError: onDismissNoticeError,
          onDismissNoticeStatus: onDismissNoticeStatus,
        );
        if (span == TraySpan.full) {
          return Padding(
            padding: const EdgeInsets.all(AppDims.gutter),
            child: tray,
          );
        }
        final compact = MediaQuery.sizeOf(context).width < 1500;
        return WorkflowPage(
          step: step,
          hideGuide: span == TraySpan.wide,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: sourceTrayWidth(compact: compact, span: span),
                child: tray,
              ),
              const SizedBox(width: AppDims.gutter),
              Expanded(child: beside),
            ],
          ),
        );
      },
    );
  }
}

/// 左ペイン: 画像ソースの統合トレイ。
///
/// VTV / フォルダ / タスクファイルの 3 種を 3 つのアイコンから追加し、
/// 取り込んだ画像をサムネイル縦リストで表示する。ドラッグで枠へ渡す。
class SourceTray extends StatefulWidget {
  const SourceTray({
    super.key,
    this.scope = 'tray',
    this.showTopNotice = false,
    this.noticeStatus,
    this.noticeError,
    this.noticeErrorDetail,
    this.noticeBusy = false,
    this.onDismissNoticeError,
    this.onDismissNoticeStatus,
  });

  /// 画面を切り替えても同じキーが衝突しないようにする識別子。
  final String scope;
  final bool showTopNotice;
  final String? noticeStatus;
  final String? noticeError;
  final String? noticeErrorDetail;
  final bool noticeBusy;
  final VoidCallback? onDismissNoticeError;
  final VoidCallback? onDismissNoticeStatus;

  @override
  State<SourceTray> createState() => _SourceTrayState();
}

class _SourceTrayState extends State<SourceTray> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _vtvGroup = TextEditingController(text: '1');
  final TextEditingController _vtvTask = TextEditingController(text: '1');
  final ScrollController _listScroll = ScrollController();
  int _ordinal = 1;
  bool _loading = false;
  String? _revealedLinkedImageId;

  @override
  void initState() {
    super.initState();
    trayThumbnailSize.addListener(_thumbnailSizeChanged);
  }

  void _thumbnailSizeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    trayThumbnailSize.removeListener(_thumbnailSizeChanged);
    _search.dispose();
    _vtvGroup.dispose();
    _vtvTask.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  void _scheduleRevealLinkedSource(AppState state) {
    final frameId = state.selectedFrameId;
    final linkedId = frameId == null
        ? null
        : libraryImageIdForBoundFrame(
            frameId: frameId,
            projectJson: state.projectJson,
            projectDirectory: state.projectDirectory,
            preferredSlideId: state.selectedSlideId,
            sources: state.librarySources,
          );
    if (linkedId == _revealedLinkedImageId) return;
    _revealedLinkedImageId = linkedId;
    if (linkedId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _revealedLinkedImageId != linkedId) return;
      unawaited(_revealLinkedImage(linkedId, state));
    });
  }

  /// 遅延構築のグリッド向けに、表示順インデックスから概算位置へスクロールする。
  Future<void> _revealLinkedImage(String imageId, AppState state) async {
    if (!_listScroll.hasClients) return;
    final query = _search.text.trim().toLowerCase();
    final ordered = <String>[];
    for (final source in state.librarySources) {
      for (final group in source.groups) {
        final images = query.isEmpty
            ? group.images
            : group.images
                  .where((image) => image.name.toLowerCase().contains(query))
                  .toList();
        for (final image in images) {
          ordered.add(image.id);
        }
      }
    }
    final index = ordered.indexOf(imageId);
    if (index < 0) return;
    final max = _listScroll.position.maxScrollExtent;
    if (max <= 0) return;
    final ratio = ordered.length <= 1 ? 0.0 : index / (ordered.length - 1);
    final rough = (max * ratio).clamp(0.0, max);
    await _listScroll.animateTo(
      rough,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Widget? _cachedTray;
  String? _cachedProject;
  Locale? _cachedLocale;

  @override
  void setState(VoidCallback fn) {
    // 検索や読み込みなど、この一覧自身の変更は非表示中でも反映する。
    _cachedTray = null;
    super.setState(fn);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final visible = TickerMode.valuesOf(context).enabled;
    final locale = Localizations.maybeLocaleOf(context);
    if (!visible &&
        _cachedTray != null &&
        _cachedProject == state.projectPath &&
        _cachedLocale == locale) {
      return _cachedTray!;
    }
    _cachedProject = state.projectPath;
    _cachedLocale = locale;
    return _cachedTray = _buildTray(context, state);
  }

  Widget _buildTray(BuildContext context, AppState state) {
    final scheme = Theme.of(context).colorScheme;
    final filter = _search.text.trim().toLowerCase();
    final visibleIds = filter.isEmpty
        ? null
        : libraryImageIdsMatchingNameFilter(state.librarySources, filter);
    final image = state.selectedLibraryImage;
    final frame = state.selectedFrameId;
    final linkedImageId = frame == null
        ? null
        : libraryImageIdForBoundFrame(
            frameId: frame,
            projectJson: state.projectJson,
            projectDirectory: state.projectDirectory,
            preferredSlideId: state.selectedSlideId,
            sources: state.librarySources,
          );
    _scheduleRevealLinkedSource(state);
    final canAssign =
        state.result?.elements.any(
          (element) =>
              element.elementId == frame &&
              element.kind == 'image_frame' &&
              element.fitMode == 'contain',
        ) ??
        false;
    return ValueListenableBuilder<TraySpan>(
      valueListenable: traySpan,
      builder: (context, span, _) => Card(
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.showTopNotice) ...[
                    NoticeBar(
                      status: widget.noticeStatus,
                      error: widget.noticeError,
                      errorDetail: widget.noticeErrorDetail,
                      busy: widget.noticeBusy,
                      onDismissError: widget.onDismissNoticeError,
                      onDismissStatus: widget.onDismissNoticeStatus,
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      const Icon(Icons.photo_library_outlined, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        _l.imageSources,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        key: Key('${widget.scope}-widen'),
                        tooltip: span == TraySpan.wide
                            ? _l.restoreTrayWidth
                            : _l.widenTray,
                        icon: Icon(
                          span == TraySpan.wide
                              ? Icons.unfold_less
                              : Icons.unfold_more,
                          size: 18,
                        ),
                        onPressed: () => traySpan.value = span == TraySpan.wide
                            ? TraySpan.normal
                            : TraySpan.wide,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                      ),
                      IconButton(
                        key: Key('${widget.scope}-fullscreen'),
                        tooltip: span == TraySpan.full
                            ? _l.trayExitFullscreen
                            : _l.trayFullscreen,
                        icon: Icon(
                          span == TraySpan.full
                              ? Icons.fullscreen_exit
                              : Icons.fullscreen,
                          size: 18,
                        ),
                        onPressed: () => traySpan.value = span == TraySpan.full
                            ? TraySpan.normal
                            : TraySpan.full,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                      ),
                      Text(
                        state.totalLibraryImages == 0
                            ? '-'
                            : _l.imageCount(state.totalLibraryImages),
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _ActionRow(
                    loading: _loading,
                    onFolder: _addFolder,
                    onFiles: _addFiles,
                    onVtv: () => _showVtvPicker(context),
                    onTaskFile: _addTaskFile,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: Key('${widget.scope}-search'),
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: _l.filterByName,
                      suffixIcon: filter.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear),
                              tooltip:
                                  Localizations.localeOf(context).languageCode ==
                                      'en'
                                  ? 'Clear search'
                                  : '検索条件をクリア',
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (state.totalLibraryImages > 0)
                    _InclusionBar(
                      scope: widget.scope,
                      filteredCount: visibleIds?.length,
                      total: state.totalLibraryImages,
                      maxOrdinal: _maxOrdinal(state),
                      ordinal: _ordinal,
                      onOrdinal: (value) => setState(() => _ordinal = value),
                      onAll: () => state.setLibraryImageIdsIncluded(
                        visibleIds ??
                            libraryImageIdsMatchingNameFilter(
                              state.librarySources,
                              filter,
                            ),
                        included: true,
                      ),
                      onNone: () => state.setLibraryImageIdsIncluded(
                        visibleIds ??
                            libraryImageIdsMatchingNameFilter(
                              state.librarySources,
                              filter,
                            ),
                        included: false,
                      ),
                      onOnlyOrdinal: () {
                        final ordinal = _clampedOrdinal(state);
                        state.setLibraryImageIdsIncluded(
                          _idsAtOrdinal(state, ordinal),
                          included: true,
                          onlyThese: true,
                        );
                      },
                      onAddOrdinal: () {
                        final ordinal = _clampedOrdinal(state);
                        state.setLibraryImageIdsIncluded(
                          _idsAtOrdinal(state, ordinal),
                          included: true,
                        );
                      },
                    ),
                  if (state.totalLibraryImages > 0)
                    _buildThumbnailSizeControl(),
                  Expanded(
                    child: _buildList(state, linkedImageId: linkedImageId),
                  ),
                  if (image != null) ...[
                    Builder(
                      builder: (context) {
                        final l10n = AppLocalizations.of(context);
                        final assignBusy = state.busy || _loading;
                        final assignEnabled =
                            !assignBusy && canAssign && frame != null;
                        return withDisabledReason(
                          enabled: assignEnabled,
                          reason: assignEnabled || assignBusy
                              ? null
                              : l10n.assignNeedsSelection,
                          child: OutlinedButton.icon(
                            key: Key('${widget.scope}-assign-selected'),
                            icon: const Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 16,
                            ),
                            label: Text(l10n.placeInSelectedFrame),
                            onPressed: assignEnabled
                                ? () {
                                    final frameId = frame;
                                    if (frameId == null) return;
                                    AppScope.serviceOf(
                                      context,
                                    ).assignLibraryImage(
                                      frameId: frameId,
                                      image: image,
                                      slideId: state.selectedSlideId,
                                    );
                                  }
                                : null,
                          ),
                        );
                      },
                    ),
                  ],
                  // 展開後は配置済みの画像があるので、トレイを空にするのは 1 枚目の編集だけ。
                  if (state.librarySources.isNotEmpty &&
                      widget.scope != 'expand') ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      key: Key('${widget.scope}-clear'),
                      onPressed: _loading || state.busy
                          ? null
                          : () async {
                              final service = AppScope.serviceOf(context);
                              final project = state.projectPath;
                              if (state.totalLibraryImages > 0 &&
                                  !await _confirmRemoval(
                                    state.totalLibraryImages,
                                  )) {
                                return;
                              }
                              if (!mounted ||
                                  state.projectPath != project ||
                                  state.busy) {
                                return;
                              }
                              await service.clearTray();
                              if (!mounted) return;
                              _evictImageCache();
                            },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                      label: Text(_l.clearTray),
                    ),
                  ],
                ],
              ),
            ),
            if (_loading)
              Positioned.fill(
                child: ColoredBox(
                  color: Colors.white.withValues(alpha: 0.72),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 3),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            _l.loadingLibraryImages,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnailSizeControl() {
    final english = AppLocale.instance.locale.languageCode == 'en';
    final size = trayThumbnailSize.value;
    final names = english
        ? const ['Small', 'Medium', 'Standard', 'Large']
        : const ['小', 'やや小', '標準', '大'];
    final label = english ? 'Image size' : '画像の大きさ';
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          Text(label, style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(width: 4),
          IconButton(
            key: Key('${widget.scope}-thumbnail-smaller'),
            tooltip: english ? 'Smaller images' : '一覧の画像を小さくする',
            icon: const Icon(Icons.remove, size: 16),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 26, height: 28),
            onPressed: size > 0
                ? () => trayThumbnailSize.value = size - 1
                : null,
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                tickMarkShape: SliderTickMarkShape.noTickMark,
              ),
              child: Slider(
                key: Key('${widget.scope}-thumbnail-size'),
                value: size.toDouble(),
                min: 0,
                max: 3,
                divisions: 3,
                label: names[size],
                semanticFormatterCallback: (value) =>
                    '$label ${names[value.round()]}',
                onChanged: (value) => trayThumbnailSize.value = value.round(),
              ),
            ),
          ),
          IconButton(
            key: Key('${widget.scope}-thumbnail-larger'),
            tooltip: english ? 'Larger images' : '一覧の画像を大きくする',
            icon: const Icon(Icons.add, size: 16),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 26, height: 28),
            onPressed: size < 3
                ? () => trayThumbnailSize.value = size + 1
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildList(AppState state, {required String? linkedImageId}) {
    final query = _search.text.trim().toLowerCase();
    final sources = state.librarySources;
    if (sources.isEmpty) {
      return _EmptyPlaceholder();
    }

    // 大量画像時は全サムネを同時構築せず、スクロール可視範囲だけデコードする。
    _tuneImageCache(state.totalLibraryImages);

    final slivers = <_TraySection>[];
    for (final source in sources) {
      final keepEmpty = query.isEmpty && sourceGroupsByComment(source);
      final visibleById = <String, LibraryGroup>{};
      for (final group in source.groups) {
        final images = query.isEmpty
            ? group.images
            : group.images
                  .where((image) => image.name.toLowerCase().contains(query))
                  .toList();
        if (keepEmpty || images.isNotEmpty) {
          visibleById[group.id] = LibraryGroup(
            id: group.id,
            label: group.label,
            images: images,
          );
        }
      }
      if (visibleById.isEmpty) continue;

      slivers.add(
        _TraySection.header(
          () => _buildSourceHeader(context, state, source),
          ValueKey('source-header:${source.id}'),
        ),
      );
      for (final group in source.groups) {
        final visible = visibleById[group.id];
        if (visible == null) continue;
        final images = visible.images;

        slivers.add(
          _TraySection.header(() => DragTarget<LibraryImage>(
              key: Key('${widget.scope}-drop:${group.id}'),
              onWillAcceptWithDetails: (details) {
                final image = details.data;
                if (image.sourceId != source.id) return false;
                return !group.images.any((item) => item.id == image.id);
              },
              onAcceptWithDetails: (details) {
                state.moveLibraryImage(
                  imageId: details.data.id,
                  sourceId: source.id,
                  groupId: group.id,
                );
              },
              builder: (context, candidate, rejected) {
                final hovering = candidate.isNotEmpty;
                final scheme = Theme.of(context).colorScheme;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  margin: const EdgeInsets.only(bottom: 4),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: hovering
                        ? scheme.primaryContainer.withValues(alpha: 0.45)
                        : null,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: hovering ? scheme.primary : Colors.transparent,
                    ),
                  ),
                  child: _GroupHeader(
                    scope: widget.scope,
                    sourceId: source.id,
                    group: visible,
                    onIncluded: (included) => state.setLibraryImageIdsIncluded({
                      for (final image in visible.images) image.id,
                    }, included: included),
                    onAddFiles: sourceGroupsByComment(source)
                        ? () => _addFilesToGroup(source, group)
                        : null,
                    onPaste: sourceGroupsByComment(source)
                        ? () => _pasteIntoGroup(source, group)
                        : null,
                    onDelete: isCatchAllGroup(group)
                        ? null
                        : () => _deleteGroup(source, group),
                  ),
                );
              },
            ), ValueKey('group-header:${source.id}:${group.id}')),
        );

        if (images.isEmpty) continue;

        slivers.add(
          _TraySection.images(
            images.length,
            ValueKey('group-images:${source.id}:${group.id}'),
                    (context, index) {
                      final image = images[index];
                      return DragTarget<LibraryImage>(
                        onWillAcceptWithDetails: (details) {
                          final dragged = details.data;
                          if (dragged.sourceId != source.id) return false;
                          return !group.images.any(
                            (item) => item.id == dragged.id,
                          );
                        },
                        onAcceptWithDetails: (details) {
                          state.moveLibraryImage(
                            imageId: details.data.id,
                            sourceId: source.id,
                            groupId: group.id,
                          );
                        },
                        builder: (context, candidate, rejected) {
                          return _Thumbnail(
                            key: Key('${widget.scope}:${image.id}'),
                            scope: widget.scope,
                            image: image,
                            selected: image.id == state.selectedLibraryImageId,
                            linked: image.id == linkedImageId,
                            onTap: () => state.selectLibraryImage(image.id),
                            onIncluded: (included) => state
                                .setLibraryImageIncluded(image.id, included),
                            onDelete: () async {
                              final name = image.name;
                              await AppScope.serviceOf(
                                context,
                              ).removeLibraryImage(image.id);
                              if (!context.mounted) return;
                              AppScope.stateOf(
                                context,
                              ).setStatus(_l.trayRemovedNotice(name));
                            },
                            source: source,
                            highlighted: candidate.isNotEmpty,
                          );
                        },
                      );
                    },
          ),
        );
      }
    }

    if (slivers.isEmpty) {
      if (query.isNotEmpty) {
        final english = Localizations.localeOf(context).languageCode == 'en';
        return Center(
          key: Key('${widget.scope}-no-search-results'),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.search_off, size: 36),
                const SizedBox(height: 10),
                Text(
                  english
                      ? 'No images match "${_search.text.trim()}".'
                      : '「${_search.text.trim()}」に一致する画像はありません。',
                  textAlign: TextAlign.center,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                TextButton(
                  key: Key('${widget.scope}-reset-search'),
                  onPressed: () => setState(_search.clear),
                  child: Text(english ? 'Clear search' : '検索条件をクリア'),
                ),
              ],
            ),
          ),
        );
      }
      return _EmptyPlaceholder();
    }
    // 右側余白でスクロールバーと操作ボタンの誤タップを防ぐ。
    // Scrollbar は Material の標準表示に任せ、二重表示しない。
    return Padding(
      padding: const EdgeInsets.only(right: 16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth - 8;
          final columns = trayThumbnailColumns(width, trayThumbnailSize.value);
          final cell = (width - 6 * (columns - 1)) / columns;
          // グループ数が多い場合も、表示範囲の見出しと画像行だけを構築する。
          final rows = <(_TraySection, int)>[];
          for (final section in slivers) {
            if (section.header != null) {
              rows.add((section, 0));
            } else {
              for (var start = 0; start < section.count; start += columns) {
                rows.add((section, start));
              }
            }
          }
          return CustomScrollView(
            key: Key('${widget.scope}-list'),
            controller: _listScroll,
            slivers: [
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final (section, start) = rows[index];
                    final header = section.header;
                    if (header != null) {
                      return KeyedSubtree(
                        key: ValueKey((section.key, start)),
                        child: header(),
                      );
                    }
                    final end = (start + columns).clamp(0, section.count);
                    final last = end == section.count;
                    return Padding(
                      key: ValueKey((section.key, start)),
                      padding: EdgeInsets.fromLTRB(4, 0, 4, last ? 8 : 6),
                      child: SizedBox(
                        height: cell,
                        child: Row(
                          children: [
                            for (var i = start; i < end; i++) ...[
                              if (i > start) const SizedBox(width: 6),
                              SizedBox(
                                width: cell,
                                height: cell,
                                child: section.imageBuilder!(context, i),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                  childCount: rows.length,
                  addAutomaticKeepAlives: false,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSourceHeader(
    BuildContext context,
    AppState state,
    LibrarySource source,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              localizeUiLabel(source.label, _l),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            key: Key('${widget.scope}-add-group:${source.id}'),
            icon: const Icon(Icons.create_new_folder_outlined, size: 16),
            tooltip: _l.addGroup,
            onPressed: () => _addGroup(source),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
          ),
          if (source.imageCount > 0 || sourceGroupsByComment(source))
            PopupMenuButton<String>(
              key: Key('${widget.scope}-classify:${source.id}'),
              tooltip: _l.classifyByName,
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.drive_file_move_outlined, size: 16),
              onSelected: (value) {
                if (_loading) return;
                if (value == 'files') _classifyFiles(source);
                if (value == 'paste') _classifyClipboard(source);
                if (value == 'ai') _classifyWithOllama(source);
                if (value == 'cloud') _classifyWithCloud(source);
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'files',
                  child: Text(_l.classifyPickedFiles),
                ),
                PopupMenuItem(
                  value: 'paste',
                  child: Text(_l.classifyClipboard),
                ),
                PopupMenuItem(value: 'ai', child: Text(_l.classifyWithAi)),
                PopupMenuItem(
                  value: 'cloud',
                  child: Text(_l.classifyWithCloud),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: IconButton(
              key: Key('tray-remove:${source.id}'),
              icon: const Icon(Icons.close, size: 16),
              tooltip: _l.removeSource,
              onPressed: () async {
                final service = AppScope.serviceOf(context);
                final project = state.projectPath;
                if (state.busy || _loading) return;
                if (source.imageCount > 0 &&
                    !await _confirmRemoval(
                      source.imageCount,
                      source: localizeUiLabel(source.label, _l),
                    )) {
                  return;
                }
                if (!mounted || state.projectPath != project || state.busy) {
                  return;
                }
                await service.removeLibrarySource(source.id);
                if (mounted) _evictImageCache();
              },
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
            ),
          ),
        ],
      ),
    );
  }

  void _tuneImageCache(int totalImages) {
    final cache = PaintingBinding.instance.imageCache;
    if (totalImages > 200) {
      // 縮小デコードした画像を保持し、戻るスクロールでの再デコードを減らす。
      cache.maximumSize = 300;
      cache.maximumSizeBytes = 96 << 20;
    } else {
      cache.maximumSize = 200;
      cache.maximumSizeBytes = 80 << 20;
    }
  }

  void _evictImageCache() {
    final cache = PaintingBinding.instance.imageCache;
    cache.clear();
    cache.clearLiveImages();
    _zipPreviewFutures.clear();
    _zipPreviewReady.clear();
    _zipPreviewOrder.clear();
    _zipPreviewBytesUsed = 0;
  }

  Future<void> _addGroup(LibrarySource source) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => const _NewGroupDialog(),
    );
    if (!mounted || name == null) return;
    final error = AppScope.stateOf(
      context,
    ).addLibraryGroup(sourceId: source.id, name: name);
    if (error != null) AppScope.stateOf(context).setError(error);
  }

  Future<bool> _confirmRemoval(int count, {String? source}) async {
    final english = Localizations.localeOf(context).languageCode == 'en';
    final title = source == null
        ? (english ? 'Clear the image list?' : '画像一覧を空にしますか？')
        : (english ? 'Remove "$source"?' : '「$source」を一覧から外しますか？');
    final body = english
        ? '$count images will be removed from the list, and any slides using them will lose those assignments. Original image files will not be deleted.'
        : '$count 枚の画像を一覧から外し、スライドで使用している場合はその割り当ても解除します。元の画像ファイルは削除されません。';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const Key('tray-remove-cancel'),
            autofocus: true,
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(AppLocalizations.of(dialogContext).cancel),
          ),
          FilledButton(
            key: const Key('tray-remove-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(english ? 'Remove from list' : '一覧から外す'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  void _deleteGroup(LibrarySource source, LibraryGroup group) {
    final moved = AppScope.stateOf(
      context,
    ).removeLibraryGroup(sourceId: source.id, groupId: group.id);
    if (moved > 0) {
      AppScope.stateOf(context).setStatus(
        _l.movedToCatchAll(
          localizeUiLabel(group.label, _l),
          moved,
          _l.catchAll,
        ),
      );
    }
  }

  void _showVtvPicker(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(_l.importFromVtv),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _l.vtvHint,
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('vtv-group'),
                      controller: _vtvGroup,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [_HalfWidthNumberFormatter()],
                      decoration: InputDecoration(labelText: _l.groupLabel),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const Key('vtv-task'),
                      controller: _vtvTask,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [_HalfWidthNumberFormatter()],
                      decoration: InputDecoration(labelText: _l.taskLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_l.cancel),
            ),
            FilledButton(
              key: const Key('vtv-load'),
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _loadVtv();
              },
              child: Text(_l.importAction),
            ),
          ],
        );
      },
    );
  }

  String _readTaskNumber(TextEditingController controller) {
    final text = taskNumberFieldText(controller.text);
    if (controller.text != text) {
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    return text;
  }

  Future<void> _loadVtv() async {
    final group = _readTaskNumber(_vtvGroup);
    final task = _readTaskNumber(_vtvTask);
    if (group.isEmpty || task.isEmpty) return;
    await _withLoading(() async {
      final source = await loadVtvImages(
        sourceId: _nextSourceId(),
        root: defaultVtvTaskRoot,
        groupNumber: group,
        taskNumber: task,
      );
      if (!mounted) return;
      AppScope.stateOf(context).addLibrarySource(source);
    });
  }

  Future<void> _addFolder() async {
    final path = await pickFolder();
    if (path == null) return;
    await _withLoading(() async {
      final source = await loadFolderImages(
        sourceId: _nextSourceId(),
        folderPath: path,
      );
      if (!mounted) return;
      AppScope.stateOf(context).addLibrarySource(source);
    });
  }

  Future<void> _addFiles() async {
    final files = await pickImageFiles();
    if (files.isEmpty) return;
    await _withLoading(() async {
      final source = sourceFromFiles(sourceId: _nextSourceId(), paths: files);
      if (!mounted) return;
      AppScope.stateOf(context).addLibrarySource(source);
    });
  }

  Future<void> _addTaskFile() async {
    final path = await pickTaskFile();
    if (path == null) return;
    await _withLoading(() async {
      final group = _readTaskNumber(_vtvGroup);
      final task = _readTaskNumber(_vtvTask);
      final source = await loadTaskFileImages(
        sourceId: _nextSourceId(),
        filePath: path,
        groupNumber: group.isEmpty ? '1' : group,
        taskNumber: task.isEmpty ? '1' : task,
      );
      if (!mounted) return;
      AppScope.stateOf(context).addLibrarySource(source);
    });
  }

  Future<void> _addFilesToGroup(
    LibrarySource source,
    LibraryGroup group,
  ) async {
    final files = await pickImageFiles();
    if (files.isEmpty || !mounted) return;
    _append(source.id, group.id, files);
  }

  Future<void> _pasteIntoGroup(LibrarySource source, LibraryGroup group) async {
    await _withLoading(() async {
      final paths = await clipboardImagePaths(await _clipDirectory());
      if (!mounted) return;
      _append(source.id, group.id, paths);
    });
  }

  Future<void> _classifyFiles(LibrarySource source) async {
    final files = await pickImageFiles();
    if (files.isEmpty || !mounted) return;
    await _classify(source, files);
  }

  Future<void> _classifyClipboard(LibrarySource source) async {
    await _withLoading(() async {
      final paths = await clipboardImagePaths(await _clipDirectory());
      if (!mounted) return;
      await _classify(source, paths);
    });
  }

  Future<void> _classifyWithOllama(LibrarySource source) async {
    final names = [
      for (final group in source.groups)
        for (final image in group.images)
          if (image.name.trim().isNotEmpty) image.name,
    ];
    if (names.isEmpty) {
      _tell(_l.noImagesToClassify);
      return;
    }
    final comments = _commentsByName(source);
    final instruction = await showDialog<String>(
      context: context,
      builder: (context) => _ClassifyInstructionDialog(
        categories: classificationLabels(source),
        hasComments: comments.isNotEmpty,
      ),
    );
    if (!mounted || instruction == null) return;
    final guidance = instruction.trim();
    final state = AppScope.stateOf(context);
    await _withLoading(() async {
      state.setStatus(
        instructionUsesLeadingSymbol(guidance)
            ? _l.classifyingByPrefix
            : guidance.isEmpty
            ? _l.classifyingByName
            : _l.classifyingByInstruction,
      );
      try {
        final assigned = await OllamaFilenameClassifier().classify(
          names: names,
          categories: classificationLabels(source),
          instruction: guidance,
          comments: comments,
          onProgress: (completed, total) {
            state.setStatus(
              guidance.isEmpty
                  ? _l.classifyingMissingName(completed, total)
                  : _l.classifyingProgress(completed, total),
            );
          },
        );
        final moved = state.reclassifyLibrary(
          sourceId: source.id,
          categoryByName: assigned,
        );
        state.setStatus(
          moved == 0
              ? _l.classificationUnchanged
              : _l.classificationUpdated(moved),
        );
        if (mounted) {
          _tell(
            moved == 0
                ? _l.classificationUnchanged
                : _l.classificationUpdated(moved),
          );
        }
      } on OllamaClassifyException catch (exc) {
        state.setError(exc.message);
      } catch (_) {
        state.setError(_l.classificationFailed);
      }
    });
  }

  Future<void> _classifyWithCloud(LibrarySource source) async {
    final names = <String>[];
    final seen = <String>{};
    for (final group in source.groups) {
      for (final image in group.images) {
        final name = image.name.trim();
        if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
        names.add(name);
      }
    }
    if (names.isEmpty) {
      _tell(_l.noImagesToClassify);
      return;
    }
    final categories = classificationLabels(source);
    final comments = _commentsByName(source);
    final result = await showDialog<({String instruction, String reply})>(
      context: context,
      builder: (context) => _CloudClassifyDialog(
        names: names,
        categories: categories,
        comments: comments,
      ),
    );
    if (!mounted || result == null) return;
    final state = AppScope.stateOf(context);
    try {
      final assigned = parseExternalClassification(
        result.reply,
        names: names,
        categories: categories,
        instruction: result.instruction,
      );
      final moved = state.reclassifyLibrary(
        sourceId: source.id,
        categoryByName: assigned,
      );
      final message = moved == 0
          ? _l.classificationUnchanged
          : _l.classificationUpdated(moved);
      state.setStatus(message);
      _tell(message);
    } on OllamaClassifyException catch (exc) {
      state.setError(exc.message);
    } catch (_) {
      state.setError(_l.classificationFailed);
    }
  }

  Future<void> _classify(LibrarySource source, List<String> paths) async {
    final result = classifyPathsByFileName(paths, source.groups);
    var added = 0;
    for (final entry in result.byGroupId.entries) {
      added += AppScope.stateOf(context).appendLibraryImages(
        sourceId: source.id,
        groupId: entry.key,
        paths: entry.value,
      );
    }
    if (result.unmatched.isNotEmpty && mounted) {
      final groupId = await _askUnmatchedGroup(
        source.groups,
        result.unmatched.length,
      );
      if (groupId != null && mounted) {
        added += AppScope.stateOf(context).appendLibraryImages(
          sourceId: source.id,
          groupId: groupId,
          paths: result.unmatched,
        );
      }
    }
    if (!mounted) return;
    _tell(added == 0 ? _l.noImagesToAdd : _l.addedToGroups(added));
  }

  Future<String?> _askUnmatchedGroup(List<LibraryGroup> groups, int count) {
    var selected = groups.isEmpty ? null : groups.first.id;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setLocal) {
            return AlertDialog(
              title: Text(_l.unclassifiedImages(count)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_l.unclassifiedHelp),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const Key('unmatched-group'),
                    initialValue: selected,
                    isExpanded: true,
                    items: [
                      for (final group in groups)
                        DropdownMenuItem(
                          value: group.id,
                          child: Text(localizeUiLabel(group.label, _l)),
                        ),
                    ],
                    onChanged: (value) => setLocal(() => selected = value),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(_l.doNotAdd),
                ),
                FilledButton(
                  key: const Key('unmatched-accept'),
                  onPressed: selected == null
                      ? null
                      : () => Navigator.of(dialogContext).pop(selected),
                  child: Text(_l.addToThisGroup),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _append(String sourceId, String groupId, List<String> paths) {
    final added = AppScope.stateOf(
      context,
    ).appendLibraryImages(sourceId: sourceId, groupId: groupId, paths: paths);
    _tell(added == 0 ? _l.noImagesToAdd : _l.addedImages(added));
  }

  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<Directory> _clipDirectory() async {
    final workspace = AppScope.stateOf(context).projectDirectory;
    if (workspace == null) throw FormatException(_l.errProjectNotReady);
    final directory = Directory(
      '$workspace${Platform.pathSeparator}clipboard-images',
    );
    await directory.create(recursive: true);
    return directory;
  }

  int _maxOrdinal(AppState state) {
    var maxOrdinal = 0;
    for (final source in state.librarySources) {
      for (final group in source.groups) {
        if (group.images.length > maxOrdinal) maxOrdinal = group.images.length;
      }
    }
    return maxOrdinal;
  }

  int _clampedOrdinal(AppState state) {
    final maxOrdinal = _maxOrdinal(state);
    if (maxOrdinal < 1) return 1;
    if (_ordinal > maxOrdinal) return maxOrdinal;
    return _ordinal < 1 ? 1 : _ordinal;
  }

  /// 各コメント（グループ）の、表示順で n 番目の画像。
  Set<String> _idsAtOrdinal(AppState state, int ordinal) {
    return {
      for (final source in state.librarySources)
        for (final group in source.groups)
          if (ordinal >= 1 && ordinal <= group.images.length)
            group.images[ordinal - 1].id,
    };
  }

  String _nextSourceId() {
    return AppScope.stateOf(context).nextSourceId();
  }

  Future<void> _withLoading(Future<void> Function() body) async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      await body();
    } on FormatException catch (exc) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(exc.message)));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.loading,
    required this.onFolder,
    required this.onFiles,
    required this.onVtv,
    required this.onTaskFile,
  });

  final bool loading;
  final VoidCallback onFolder;
  final VoidCallback onFiles;
  final VoidCallback onVtv;
  final VoidCallback onTaskFile;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _IconAction(
            key: const Key('tray-add-vtv'),
            icon: Icons.memory,
            label: 'VTV',
            tooltip: _l.trayAddVtvTip,
            onPressed: loading ? null : onVtv,
          ),
        ),
        Expanded(
          child: _IconAction(
            key: const Key('tray-add-folder'),
            icon: Icons.folder_outlined,
            label: _l.folder,
            tooltip: _l.trayAddFolderTip,
            onPressed: loading ? null : onFolder,
          ),
        ),
        Expanded(
          child: _IconAction(
            key: const Key('tray-add-files'),
            icon: Icons.image_outlined,
            label: _l.file,
            tooltip: _l.trayAddFilesTip,
            onPressed: loading ? null : onFiles,
          ),
        ),
        Expanded(
          child: _IconAction(
            key: const Key('tray-add-task'),
            icon: Icons.archive_outlined,
            label: _l.trayAddTaskFile,
            tooltip: _l.trayAddTaskTip,
            minWidth: 72,
            onPressed: loading ? null : onTaskFile,
          ),
        ),
      ],
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.minWidth = 60,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: BoxConstraints(minWidth: minWidth),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: enabled ? scheme.primary : scheme.outline,
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: enabled ? scheme.onSurface : scheme.outline,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InclusionBar extends StatelessWidget {
  const _InclusionBar({
    required this.scope,
    required this.filteredCount,
    required this.total,
    required this.maxOrdinal,
    required this.ordinal,
    required this.onOrdinal,
    required this.onAll,
    required this.onNone,
    required this.onOnlyOrdinal,
    required this.onAddOrdinal,
  });

  final String scope;
  final int? filteredCount;
  final int total;
  final int maxOrdinal;
  final int ordinal;
  final ValueChanged<int> onOrdinal;
  final VoidCallback onAll;
  final VoidCallback onNone;
  final VoidCallback onOnlyOrdinal;
  final VoidCallback onAddOrdinal;

  @override
  Widget build(BuildContext context) {
    final shown = maxOrdinal < 1 ? 1 : ordinal.clamp(1, maxOrdinal);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (filteredCount != null) Text('$filteredCount / $total'),
        Row(
          children: [
            _CompactButton(
              buttonKey: Key('$scope-include-all'),
              label: _l.useAll,
              onPressed: onAll,
            ),
            _CompactButton(
              buttonKey: Key('$scope-include-none'),
              label: _l.clearAll,
              onPressed: onNone,
            ),
          ],
        ),
        if (filteredCount == null && maxOrdinal >= 2) ...[
          const SizedBox(height: 4),
          Text(_l.sameIndex, style: Theme.of(context).textTheme.labelSmall),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: _OrdinalSelector(
                  key: Key('$scope-ordinal'),
                  value: shown,
                  count: maxOrdinal,
                  onChanged: onOrdinal,
                ),
              ),
              _CompactButton(
                buttonKey: Key('$scope-ordinal-only'),
                label: _l.useOnly,
                tooltip: _l.useOnlyTooltip,
                onPressed: onOnlyOrdinal,
              ),
              _CompactButton(
                buttonKey: Key('$scope-ordinal-add'),
                label: _l.add,
                tooltip: _l.alsoUse,
                onPressed: onAddOrdinal,
              ),
            ],
          ),
        ],
        const SizedBox(height: 6),
      ],
    );
  }
}

/// 閉じている間は選択中の番号だけを作り、開いたときも見える番号だけを作る。
class _OrdinalSelector extends StatefulWidget {
  const _OrdinalSelector({
    super.key,
    required this.value,
    required this.count,
    required this.onChanged,
  });

  final int value;
  final int count;
  final ValueChanged<int> onChanged;

  @override
  State<_OrdinalSelector> createState() => _OrdinalSelectorState();
}

class _OrdinalSelectorState extends State<_OrdinalSelector> {
  final MenuController _menu = MenuController();
  ScrollController? _scroll;
  static const double _itemHeight = 48;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_menu.isOpen) {
      _menu.close();
    } else {
      _menu.open();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final screenHeight = MediaQuery.sizeOf(context).height;
        final maxHeight = (screenHeight * 0.6).clamp(48.0, 384.0);
        final height = (widget.count * _itemHeight + 16).clamp(0.0, maxHeight);
        return MenuAnchor(
          controller: _menu,
          alignmentOffset: const Offset(0, 2),
          style: MenuStyle(
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            backgroundColor: WidgetStatePropertyAll(theme.canvasColor),
          ),
          onOpen: () {
            _scroll?.dispose();
            final initial = ((widget.value - 1) * _itemHeight - height / 2 + _itemHeight / 2)
                .clamp(0.0, double.infinity);
            _scroll = ScrollController(initialScrollOffset: initial);
            setState(() {});
          },
          onClose: () {
            if (mounted) setState(() {});
          },
          menuChildren: [
            if (_menu.isOpen && _scroll != null)
              SizedBox(
                width: width,
                height: height,
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemExtent: _itemHeight,
                    itemCount: widget.count,
                    itemBuilder: (context, index) {
                      final number = index + 1;
                      final selected = number == widget.value;
                      return Semantics(
                        selected: selected,
                        button: true,
                        child: InkWell(
                          autofocus: selected,
                          onTap: () {
                            _menu.close();
                            if (number != widget.value) widget.onChanged(number);
                          },
                          child: Container(
                            alignment: AlignmentDirectional.centerStart,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            color: selected
                                ? theme.colorScheme.primary.withValues(alpha: 0.12)
                                : null,
                            child: Text(
                              _l.nthImage(number),
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ],
          builder: (context, controller, child) {
            return Semantics(
              button: true,
              expanded: controller.isOpen,
              label: _l.nthImage(widget.value),
              onTap: _toggle,
              excludeSemantics: true,
              child: InkWell(
                onTap: _toggle,
                enableFeedback: false,
                child: Container(
                  height: 24,
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFBDBDBD), width: 0),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _l.nthImage(widget.value),
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down,
                        color: theme.brightness == Brightness.light
                            ? Colors.grey.shade700
                            : Colors.white70,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _HalfWidthNumberFormatter extends TextInputFormatter {
  const _HalfWidthNumberFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
      return newValue;
    }
    final text = taskNumberFieldText(newValue.text);
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _CompactButton extends StatelessWidget {
  const _CompactButton({
    required this.buttonKey,
    required this.label,
    required this.onPressed,
    this.tooltip,
  });

  final Key buttonKey;
  final String label;
  final String? tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = TextButton(
      key: buttonKey,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onPressed,
      child: Text(label),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip, child: button);
  }
}

Map<String, String> _commentsByName(LibrarySource source) {
  final comments = <String, String>{};
  for (final group in source.groups) {
    for (final image in group.images) {
      final name = image.name.trim();
      if (name.isEmpty || comments.containsKey(name)) continue;
      final comment = classificationComment(
        note: image.note,
        listComment: image.listComment,
      );
      if (comment.isEmpty) continue;
      comments[name] = comment;
    }
  }
  return comments;
}

class _ClassifyInstructionDialog extends StatefulWidget {
  const _ClassifyInstructionDialog({
    required this.categories,
    required this.hasComments,
  });

  final List<String> categories;
  final bool hasComments;

  @override
  State<_ClassifyInstructionDialog> createState() =>
      _ClassifyInstructionDialogState();
}

class _ClassifyInstructionDialogState
    extends State<_ClassifyInstructionDialog> {
  final TextEditingController _instruction = TextEditingController();

  @override
  void dispose() {
    _instruction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_l.classifyInstruction),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('classify-instruction'),
              controller: _instruction,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: _l.howToSplit,
                hintText: _l.splitHint,
                alignLabelWithHint: true,
              ),
              onSubmitted: (_) => Navigator.of(context).pop(_instruction.text),
            ),
            const SizedBox(height: 8),
            _InstructionChips(
              categories: widget.categories,
              hasComments: widget.hasComments,
              selected: _instruction.text,
              onPick: (instruction) =>
                  setState(() => _instruction.text = instruction),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_l.cancel),
        ),
        FilledButton(
          key: const Key('classify-instruction-run'),
          onPressed: () => Navigator.of(context).pop(_instruction.text),
          child: Text(_l.splitWithInstruction),
        ),
      ],
    );
  }
}

class _CloudClassifyDialog extends StatefulWidget {
  const _CloudClassifyDialog({
    required this.names,
    required this.categories,
    required this.comments,
  });

  final List<String> names;
  final List<String> categories;
  final Map<String, String> comments;

  @override
  State<_CloudClassifyDialog> createState() => _CloudClassifyDialogState();
}

class _CloudClassifyDialogState extends State<_CloudClassifyDialog> {
  final TextEditingController _instruction = TextEditingController();
  final TextEditingController _reply = TextEditingController();
  bool _copied = false;

  @override
  void dispose() {
    _instruction.dispose();
    _reply.dispose();
    super.dispose();
  }

  String get _prompt => externalClassifyPrompt(
    widget.names,
    _instruction.text,
    widget.categories,
    comments: widget.comments,
  );

  Future<void> _copyPrompt() async {
    await Clipboard.setData(ClipboardData(text: _prompt));
    if (!mounted) return;
    setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(_l.cloudClassify),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_l.cloudClassifyHelp, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 12),
              TextField(
                key: const Key('cloud-classify-instruction'),
                controller: _instruction,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: _l.howToSplit,
                  hintText: _l.splitHint,
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setState(() => _copied = false),
              ),
              const SizedBox(height: 8),
              _InstructionChips(
                categories: widget.categories,
                hasComments: widget.comments.isNotEmpty,
                selected: _instruction.text,
                onPick: (instruction) {
                  _instruction.text = instruction;
                  setState(() => _copied = false);
                },
              ),
              const SizedBox(height: 4),
              Text(
                _l.cloudPromptCount(widget.names.length),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  key: const Key('cloud-classify-copy'),
                  onPressed: _copyPrompt,
                  icon: Icon(_copied ? Icons.check : Icons.copy, size: 16),
                  label: Text(_copied ? _l.copied : _l.copyPrompt),
                ),
              ),
              Container(
                constraints: const BoxConstraints(maxHeight: 160),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _prompt,
                    key: const Key('cloud-classify-prompt'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('cloud-classify-reply'),
                controller: _reply,
                minLines: 6,
                maxLines: 10,
                decoration: InputDecoration(
                  labelText: _l.aiReply,
                  alignLabelWithHint: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_l.cancel),
        ),
        FilledButton(
          key: const Key('cloud-classify-apply'),
          onPressed: _reply.text.trim().isEmpty
              ? null
              : () => Navigator.of(
                  context,
                ).pop((instruction: _instruction.text, reply: _reply.text)),
          child: Text(_l.applyResult),
        ),
      ],
    );
  }
}

class _InstructionChips extends StatelessWidget {
  const _InstructionChips({
    required this.categories,
    required this.hasComments,
    required this.onPick,
    required this.selected,
  });

  final List<String> categories;
  final bool hasComments;
  final ValueChanged<String> onPick;
  final String selected;

  @override
  Widget build(BuildContext context) {
    final known = categories.any(
      (category) => category.trim().isNotEmpty && category.trim() != 'その他',
    );
    final presets = classifyPresets(
      hasCategories: known,
      hasComments: hasComments,
    );
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final preset in presets)
          FilterChip(
            key: Key('classify-preset:${preset.id}'),
            label: Text(preset.label),
            selected: selected.trim() == preset.instruction,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onPick(preset.instruction),
          ),
      ],
    );
  }
}

class _NewGroupDialog extends StatefulWidget {
  const _NewGroupDialog();

  @override
  State<_NewGroupDialog> createState() => _NewGroupDialogState();
}

class _NewGroupDialogState extends State<_NewGroupDialog> {
  final TextEditingController _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_l.addGroup),
      content: TextField(
        key: const Key('new-group-name'),
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(
          labelText: _l.groupName,
          hintText: _l.groupNameHint,
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_l.cancel),
        ),
        TextButton(
          key: const Key('new-group-create'),
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: Text(_l.add),
        ),
      ],
    );
  }
}

class _TraySection {
  _TraySection.header(this.header, this.key)
      : count = 0,
        imageBuilder = null;

  _TraySection.images(this.count, this.key, this.imageBuilder) : header = null;

  final Widget Function()? header;
  final Key key;
  final int count;
  final IndexedWidgetBuilder? imageBuilder;
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.scope,
    required this.sourceId,
    required this.group,
    required this.onIncluded,
    this.onAddFiles,
    this.onPaste,
    this.onDelete,
  });

  final String scope;
  final String sourceId;
  final LibraryGroup group;
  final ValueChanged<bool> onIncluded;
  final VoidCallback? onAddFiles;
  final VoidCallback? onPaste;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final all = group.images.every((image) => image.included);
    final any = group.images.any((image) => image.included);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            height: 28,
            child: Checkbox(
              key: Key('$scope-group:$sourceId:${group.id}'),
              tristate: true,
              value: all ? true : (any ? null : false),
              visualDensity: VisualDensity.compact,
              onChanged: (_) => onIncluded(!all),
            ),
          ),
          Expanded(
            child: Text(
              localizeUiLabel(group.label, _l),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
          if (onAddFiles != null || onPaste != null)
            PopupMenuButton<String>(
              key: Key('$scope-add:${group.id}'),
              tooltip: _l.addImagesToGroup,
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                minimumSize: const Size(28, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.add, size: 16),
              onSelected: (value) {
                if (value == 'files') onAddFiles?.call();
                if (value == 'paste') onPaste?.call();
              },
              itemBuilder: (context) => [
                PopupMenuItem(value: 'files', child: Text(_l.addFiles)),
                PopupMenuItem(value: 'paste', child: Text(_l.pasteClipboard)),
              ],
            ),
          if (onDelete != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: IconButton(
                key: Key('$scope-remove-group:${group.id}'),
                icon: const Icon(Icons.delete_outline, size: 16),
                tooltip: group.images.isEmpty
                    ? _l.deleteEmptyGroup
                    : _l.deleteGroupMove,
                onPressed: onDelete,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
              ),
            ),
        ],
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    super.key,
    required this.scope,
    required this.image,
    required this.selected,
    required this.onTap,
    required this.onIncluded,
    required this.onDelete,
    required this.source,
    this.highlighted = false,
    this.linked = false,
  });

  final String scope;
  final LibraryImage image;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<bool> onIncluded;
  final VoidCallback onDelete;
  final LibrarySource source;
  final bool highlighted;

  /// スライド枠の選択に対応する画像ソース側の強調。選択中は保持する。
  final bool linked;

  @override
  Widget build(BuildContext context) {
    return RebuildCache<_Thumbnail>(
      value: this,
      dependencies: [
        scope,
        image,
        selected,
        linked,
        highlighted,
        source.zipCatalog,
        trayThumbnailSize.value,
      ],
      builder: _buildThumbnail,
    );
  }

  Widget _buildThumbnail(BuildContext context, Latest<_Thumbnail> latest) {
    final scheme = Theme.of(context).colorScheme;
    final emphasize = highlighted || linked || selected;
    final borderColor = emphasize ? scheme.primary : scheme.outlineVariant;
    final tile = Container(
      key: linked ? Key('$scope-linked:${image.id}') : null,
      decoration: BoxDecoration(
        color: linked
            ? scheme.primaryContainer.withValues(alpha: 0.55)
            : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor, width: emphasize ? 2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: _Preview(image: image, source: source),
    );
    final thumb = Opacity(opacity: image.included ? 1 : 0.35, child: tile);
    return Draggable<LibraryImage>(
      data: image,
      // ドラッグ中に実画像を二重デコードしない。
      feedback: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 72,
          height: 72,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.primary),
          ),
          child: Icon(Icons.image_outlined, color: scheme.primary),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: thumb),
      child: FocusableActionDetector(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              latest.value.onTap();
              return null;
            },
          ),
        },
        child: Tooltip(
          message: image.included ? image.name : _l.unusedImage(image.name),
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(child: thumb),
              // チェックは左上へ。右端スクロールバーとの誤操作を減らす。
              Positioned(
                left: 0,
                top: 0,
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: Checkbox(
                    value: image.included,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (value) => latest.value.onIncluded(value ?? false),
                  ),
                ),
              ),
              Positioned(
                left: 2,
                bottom: 2,
                child: Material(
                  color: Colors.white.withValues(alpha: 0.92),
                  shape: const CircleBorder(),
                  child: Tooltip(
                    message: _l.removeFromList,
                    child: InkWell(
                      key: Key('$scope-delete:${image.id}'),
                      customBorder: const CircleBorder(),
                      onTap: () => latest.value.onDelete(),
                      child: const Padding(
                        padding: EdgeInsets.all(5),
                        child: Icon(Icons.close, size: 14),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ZIP サムネ（PNG）キャッシュ。件数ではなく合計バイト予算で LRU する。
const _zipPreviewBudgetBytes = 12 << 20;
const _zipPreviewMaxInFlight = 2;

final _zipPreviewFutures = <(ZipCatalog, String, int), Future<Uint8List>>{};
final _zipPreviewReady = <(ZipCatalog, String, int), Uint8List>{};
final _zipPreviewOrder = <(ZipCatalog, String, int)>[];
var _zipPreviewBytesUsed = 0;
var _zipPreviewInFlight = 0;
final _zipPreviewWaiters = <Completer<void>>[];

Future<void> _acquireZipPreviewSlot() async {
  while (_zipPreviewInFlight >= _zipPreviewMaxInFlight) {
    final gate = Completer<void>();
    _zipPreviewWaiters.add(gate);
    await gate.future;
  }
  _zipPreviewInFlight++;
}

void _releaseZipPreviewSlot() {
  _zipPreviewInFlight = (_zipPreviewInFlight - 1).clamp(
    0,
    _zipPreviewMaxInFlight,
  );
  while (_zipPreviewWaiters.isNotEmpty &&
      _zipPreviewInFlight < _zipPreviewMaxInFlight) {
    _zipPreviewWaiters.removeAt(0).complete();
  }
}

void _rememberZipPreview((ZipCatalog, String, int) key, Uint8List png) {
  final previous = _zipPreviewReady.remove(key);
  if (previous != null) {
    _zipPreviewBytesUsed -= previous.lengthInBytes;
    _zipPreviewOrder.remove(key);
  }
  while (_zipPreviewBytesUsed + png.lengthInBytes > _zipPreviewBudgetBytes &&
      _zipPreviewOrder.isNotEmpty) {
    final evicted = _zipPreviewOrder.removeAt(0);
    final bytes = _zipPreviewReady.remove(evicted);
    if (bytes != null) _zipPreviewBytesUsed -= bytes.lengthInBytes;
    _zipPreviewFutures.remove(evicted);
  }
  _zipPreviewReady[key] = png;
  _zipPreviewOrder.add(key);
  _zipPreviewBytesUsed += png.lengthInBytes;
}

Future<Uint8List> _zipPreviewBytes(ZipCatalog catalog, String entry, int size) {
  final key = (catalog, entry, size);
  final cached = _zipPreviewReady[key];
  if (cached != null) {
    _zipPreviewOrder.remove(key);
    _zipPreviewOrder.add(key);
    return Future<Uint8List>.value(cached);
  }
  final existing = _zipPreviewFutures[key];
  if (existing != null) return existing;
  final future = () async {
    await _acquireZipPreviewSlot();
    try {
      if (!_zipPreviewFutures.containsKey(key) &&
          !_zipPreviewReady.containsKey(key)) {
        throw StateError('Preview evicted');
      }
      final ready = _zipPreviewReady[key];
      if (ready != null) return ready;
      final png = await zipThumbnailPng(
        catalog: catalog,
        name: entry,
        size: size,
      );
      _rememberZipPreview(key, png);
      return png;
    } finally {
      _releaseZipPreviewSlot();
      _zipPreviewFutures.remove(key);
    }
  }();
  _zipPreviewFutures[key] = future;
  return future;
}

class _Preview extends StatelessWidget {
  const _Preview({required this.image, required this.source});

  final LibraryImage image;
  final LibrarySource source;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final large = trayThumbnailSize.value == 3;
    final cachePx = large
        ? (240 * dpr).round().clamp(240, 480)
        : (108 * dpr).round().clamp(108, 216);
    final path = image.filePath;
    if (path != null) {
      // 縦横比を保って縮小デコードし、同じ大きさの枠の中央に全体を収める。
      return Image(
        image: ResizeImage(
          FileImage(File(path)),
          width: cachePx,
          height: cachePx,
          policy: ResizeImagePolicy.fit,
        ),
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.contain,
        alignment: Alignment.center,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const _Fallback(),
      );
    }
    final entry = image.archiveEntry;
    final catalog = source.zipCatalog;
    if (entry != null && catalog != null) {
      return FutureBuilder<Uint8List>(
        future: _zipPreviewBytes(catalog, entry, cachePx),
        builder: (context, snapshot) {
          if (snapshot.hasError || !snapshot.hasData) return const _Fallback();
          // zipThumbnailPng で既に縮小 PNG 化済みのため cacheWidth は付けない。
          return Image.memory(
            snapshot.data!,
            width: double.infinity,
            height: double.infinity,
            fit: BoxFit.contain,
            alignment: Alignment.center,
            filterQuality: FilterQuality.low,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const _Fallback(),
          );
        },
      );
    }
    return const _Fallback();
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.grey.shade200,
      alignment: Alignment.center,
      child: const Icon(
        Icons.image_not_supported_outlined,
        size: 20,
        color: Colors.grey,
      ),
    );
  }
}

class _EmptyPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.collections_outlined, size: 40, color: scheme.outline),
            const SizedBox(height: 10),
            Text(
              _l.emptyTrayHint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

// AppDims はテーマから読む。source_tray はカードの中で描かれるため追加は不要。
