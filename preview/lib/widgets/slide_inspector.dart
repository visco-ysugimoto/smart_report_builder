import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart' show parseReportPages;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/token_chips.dart';
import 'package:smart_report_preview/state/app_state.dart';

/// Step 3 の右ペイン: 選択スライドのタイトルと見解を編集する。
class SlideInspector extends StatefulWidget {
  const SlideInspector({super.key});

  @override
  State<SlideInspector> createState() => _SlideInspectorState();
}

class _SlideInspectorState extends State<SlideInspector> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _finding = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _findingFocus = FocusNode();
  Timer? _debounce;
  String? _appliedSlideId;
  String? _appliedProject;
  String? _modelTitle;
  String? _modelFinding;
  Future<void> Function()? _lastCommit;
  static String? _lockedCacheJson;
  static int _lockedCacheCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFromState();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _title.dispose();
    _finding.dispose();
    _titleFocus.dispose();
    _findingFocus.dispose();
    super.dispose();
  }

  void _syncFromState() {
    final state = AppScope.stateOf(context);
    final slideId = state.selectedSlideId ?? _firstSlideId(state.projectJson);
    final switched =
        slideId != _appliedSlideId || state.projectPath != _appliedProject;
    _appliedSlideId = slideId;
    _appliedProject = state.projectPath;
    final info = _findSlide(state.projectJson, slideId);
    final title = info?.title ?? '';
    final finding = info?.caption ?? '';
    final titleComposing = _isComposing(_title);
    final findingComposing = _isComposing(_finding);
    if (!titleComposing &&
        (switched || (_title.text == _modelTitle && title != _modelTitle))) {
      _title.text = title;
    }
    if (!findingComposing &&
        (switched ||
            (_finding.text == _modelFinding && finding != _modelFinding))) {
      _finding.text = finding;
    }
    _modelTitle = title;
    _modelFinding = finding;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final l10n = AppLocalizations.of(context);
    final slideId = state.selectedSlideId ?? _firstSlideId(state.projectJson);
    if (slideId == null) {
      return Card(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              l10n.selectSlideHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final info = _findSlide(state.projectJson, slideId);
    final multi = state.slideCount > 1 && state.step == WorkflowStep.expand;
    final allSlides = multi && state.editAllSlides;
    final frameId = state.selectedFrameId;
    final focus = inspectorFocus(state);
    final showTemplate = focus == InspectorFocus.template;
    final showFinding =
        focus == InspectorFocus.template || focus == InspectorFocus.caption;
    final busy = state.busy;
    final layoutScope = _layoutScopeCounts(state, slideId);
    final lockedManual =
        layoutScope == null ? 0 : _lockedManualCount(state.projectJson, layoutScope.layoutId);
    final allFieldBorder = allSlides
        ? OutlineInputBorder(
            borderSide: BorderSide(color: scheme.primary, width: 2),
          )
        : null;
    final fieldDecoration = InputDecoration(
      enabledBorder: allFieldBorder,
      focusedBorder: allFieldBorder,
    );
    final suffixAll = allSlides ? ' ${l10n.labelAllPages}' : '';
    return SharedTokenPanel(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      selection: (slideId, state.selectedFrameId, focus),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (multi)
              SegmentedButton<bool>(
                key: const Key('inspector-scope'),
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.standard,
                ),
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.looks_one_outlined, size: 18),
                    label: Text(l10n.inspectorScopeThisSlide),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.layers_outlined, size: 18),
                    label: Text(l10n.inspectorScopeAllSlides),
                  ),
                ],
                selected: {state.editAllSlides},
                onSelectionChanged: busy
                    ? null
                    : (value) async {
                        await state.flushSlideEdit();
                        state.editAllSlides = value.first;
                      },
              )
            else
              Text(
                l10n.slideOnlyEdit,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            if (allSlides && layoutScope != null) ...[
              const SizedBox(height: 10),
              Container(
                key: const Key('inspector-all-banner'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.inspectorAllBanner(layoutScope.sameLayoutCount),
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    if (lockedManual > 0)
                      Text(
                        l10n.inspectorLockedPages(lockedManual),
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (showTemplate) ...[
              const SizedBox(height: 14),
              _LabelRow(
                label: '${l10n.pageTitle}$suffixAll',
                locked: !allSlides && (info?.titleLocked ?? false),
                unlockKey: const Key('inspector-unlock-title'),
                onUnlock: busy
                    ? null
                    : () => service.unlockManual(
                        slideId: slideId,
                        target: 'title',
                      ),
              ),
              const SizedBox(height: 4),
              TextField(
                key: const Key('inspector-title'),
                controller: _title,
                focusNode: _titleFocus,
                onChanged: (_) => _schedule(slideId),
                decoration: fieldDecoration,
              ),
              TokenChips(
                controller: _title,
                focusNode: _titleFocus,
                tokens: titleTemplateTokens,
                label: l10n.pageTitle,
                onInserted: () => _schedule(slideId),
                l10n: l10n,
              ),
              if (info != null && info.title.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${l10n.currentDisplayPrefix}${info.title}',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
            if (showFinding) ...[
              const SizedBox(height: 14),
              _LabelRow(
                label: '${l10n.findingBody}$suffixAll',
                locked: !allSlides && (info?.captionLocked ?? false),
                unlockKey: const Key('inspector-unlock-caption'),
                onUnlock: busy
                    ? null
                    : () => service.unlockManual(
                        slideId: slideId,
                        target: 'caption',
                      ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: TextField(
                  key: const Key('inspector-finding'),
                  controller: _finding,
                  focusNode: _findingFocus,
                  onChanged: (_) => _schedule(slideId),
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: fieldDecoration,
                ),
              ),
              TokenChips(
                controller: _finding,
                focusNode: _findingFocus,
                tokens: captionTemplateTokens,
                label: l10n.findingBody,
                onInserted: () => _schedule(slideId),
                l10n: l10n,
              ),
              if (info != null && info.caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${l10n.currentDisplayPrefix}${info.caption}',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
            if (focus == InspectorFocus.image ||
                focus == InspectorFocus.heading)
              Expanded(
                child: ListView(
                  primary: false,
                  padding: EdgeInsets.zero,
                  children: [
                    SelectedFrameProperties(
                      part: focus == InspectorFocus.heading
                          ? SelectedPart.heading
                          : SelectedPart.frame,
                    ),
                  ],
                ),
              ),
            if (focus == InspectorFocus.text)
              const Expanded(
                child: SingleChildScrollView(child: SelectedTextProperties()),
              ),
            if (showTemplate) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('inspector-add-text'),
                onPressed: state.busy
                    ? null
                    : () => service.addFreeText(slideId: slideId),
                icon: const Icon(Icons.text_fields, size: 16),
                label: Text(l10n.addText),
              ),
            ],
            if (focus == InspectorFocus.heading &&
                !allSlides &&
                frameId != null &&
                (info?.headingLocked.contains(frameId) ?? false)) ...[
              const SizedBox(height: 8),
              _LabelRow(
                label: l10n.inspectorHeadingLocked,
                locked: true,
                unlockKey: Key('inspector-unlock-heading:$frameId'),
                onUnlock: busy
                    ? null
                    : () => service.unlockManual(
                        slideId: slideId,
                        target: 'heading:$frameId',
                      ),
              ),
            ],
            if (focus == InspectorFocus.image &&
                !allSlides &&
                frameId != null &&
                (info?.customZooms.contains(frameId) ?? false)) ...[
              const SizedBox(height: 8),
              _LabelRow(
                label: l10n.inspectorZoomLocked,
                locked: true,
                unlockLabel: l10n.inspectorMatchSlide1,
                unlockKey: Key('inspector-unlock-zoom:$frameId'),
                onUnlock: busy
                    ? null
                    : () => service.unlockManual(
                        slideId: slideId,
                        target: 'zoom:$frameId',
                      ),
              ),
            ],
            if (showTemplate) ...[
              const SizedBox(height: 8),
              Text(
                allSlides
                    ? l10n.inspectorHelpAllSlides('{comment}')
                    : l10n.inspectorHelp,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              if (multi) ...[
                const SizedBox(height: 6),
                Text(
                  key: const Key('inspector-shared-note'),
                  l10n.inspectorHelpShared,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
      ),
    );
  }

  static bool _isComposing(TextEditingController controller) {
    final range = controller.value.composing;
    return range.isValid && !range.isCollapsed;
  }

  void _schedule(String slideId) {
    _debounce?.cancel();
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final project = state.projectPath;
    // 全スライドへ書くときは、変えた欄だけを送る。送った欄がテンプレートになる。
    final allSlides =
        state.editAllSlides &&
        state.slideCount > 1 &&
        state.step == WorkflowStep.expand;
    final titleChanged = _title.text != _modelTitle;
    final captionChanged = _finding.text != _modelFinding;
    final title = !allSlides || titleChanged ? _title.text : null;
    final caption = !allSlides || captionChanged ? _finding.text : null;
    if (!titleChanged && !captionChanged) {
      if (identical(state.pendingSlideEdit, _lastCommit))
        state.pendingSlideEdit = null;
      return;
    }
    late final Future<void> Function() commit;
    commit = () async {
      if (!identical(state.pendingSlideEdit, commit) ||
          state.projectPath != project)
        return;
      _debounce?.cancel();
      state.pendingSlideEdit = null;
      try {
        await service.editSlide(
          slideId: slideId,
          title: title,
          caption: caption,
          propagateError: true,
        );
      } catch (_) {
        if (state.projectPath == project) state.pendingSlideEdit ??= commit;
        rethrow;
      }
    };
    state.pendingSlideEdit = commit;
    _lastCommit = commit;
    _debounce = Timer(const Duration(seconds: 1), () async {
      try {
        if (identical(state.pendingSlideEdit, commit)) {
          await state.flushSlideEdit();
        }
      } catch (_) {
        // editSlide posts the error to AppState. The draft remains available.
      }
    });
  }

  ({String layoutId, int sameLayoutCount})? _layoutScopeCounts(
    AppState state,
    String slideId,
  ) {
    final json = state.projectJson;
    if (json == null) return null;
    try {
      final parsed = parseReportPages(json);
      var page;
      for (final item in parsed.pages) {
        if (item.id == slideId) {
          page = item;
          break;
        }
      }
      if (page == null) return null;
      final count = parsed.pages.where((p) => p.layoutId == page.layoutId).length;
      return (layoutId: page.layoutId, sameLayoutCount: count);
    } on FormatException {
      return null;
    }
  }

  int _lockedManualCount(String? json, String layoutId) {
    if (json == null) return 0;
    if (_lockedCacheJson == json) return _lockedCacheCount;
    var locked = 0;
    try {
      final parsed = parseReportPages(json);
      final ids = parsed.pages
          .where((p) => p.layoutId == layoutId)
          .map((p) => p.id)
          .toSet();
      final decoded = decodeProjectJson(json);
      if (decoded is Map && decoded['slides'] is List) {
        for (final raw in decoded['slides']) {
          if (raw is! Map) continue;
          final id = '${raw['id']}';
          if (!ids.contains(id)) continue;
          final slide = raw['slide'];
          if (slide is! Map) continue;
          var pageLocked = slide['titleLocked'] == true;
          final bindings = slide['bindings'];
          if (bindings is List) {
            for (final binding in bindings) {
              if (binding is Map &&
                  binding['elementId'] == 'text-caption' &&
                  binding['textLocked'] == true) {
                pageLocked = true;
                break;
              }
            }
          }
          if (pageLocked) locked++;
        }
      }
    } on FormatException {
      locked = 0;
    }
    _lockedCacheJson = json;
    _lockedCacheCount = locked;
    return locked;
  }

  String? _firstSlideId(String? json) {
    if (json == null) return null;
    try {
      final decoded = decodeProjectJson(json);
      if (decoded is! Map) return null;
      final slides = decoded['slides'];
      if (slides is List && slides.isNotEmpty) {
        return '${(slides.first as Map)['id']}';
      }
      return '${(decoded['slide'] as Map?)?['id'] ?? ''}';
    } on FormatException {
      return null;
    }
  }

  _SlideInfo? _findSlide(String? json, String? slideId) {
    if (json == null || slideId == null) return null;
    try {
      final decoded = decodeProjectJson(json);
      if (decoded is! Map) return null;
      final slides = decoded['slides'];
      Map<String, Object?>? slide;
      if (slides is List) {
        for (final raw in slides) {
          if (raw is Map && '${raw['id']}' == slideId) {
            slide = Map<String, Object?>.from(raw['slide'] as Map? ?? const {});
            break;
          }
        }
      } else if (decoded['slide'] is Map) {
        slide = Map<String, Object?>.from(decoded['slide'] as Map);
      }
      if (slide == null) return null;
      final bindings = slide['bindings'];
      String caption = '';
      var captionLocked = false;
      final headingLocked = <String>{};
      if (bindings is List) {
        for (final raw in bindings) {
          if (raw is! Map) continue;
          if (raw['headingLocked'] == true)
            headingLocked.add('${raw['elementId']}');
          if (raw['elementId'] == 'text-caption' && raw['text'] is String) {
            caption = raw['text'] as String;
            captionLocked = raw['textLocked'] == true;
          }
        }
      }
      final customZooms = <String>{};
      final rois = slide['rois'];
      if (rois is List) {
        for (final raw in rois) {
          if (raw is Map &&
              raw['custom'] == true &&
              raw['zoomElementId'] != null) {
            customZooms.add('${raw['zoomElementId']}');
          }
        }
      }
      return _SlideInfo(
        title: '${slide['title'] ?? ''}',
        caption: caption,
        titleLocked: slide['titleLocked'] == true,
        captionLocked: captionLocked,
        headingLocked: headingLocked,
        customZooms: customZooms,
      );
    } on FormatException {
      return null;
    }
  }
}

class _SlideInfo {
  const _SlideInfo({
    required this.title,
    required this.caption,
    this.titleLocked = false,
    this.captionLocked = false,
    this.headingLocked = const {},
    this.customZooms = const {},
  });

  final String title;
  final String caption;
  final bool titleLocked;
  final bool captionLocked;
  final Set<String> headingLocked;
  final Set<String> customZooms;
}

/// 欄の見出し。手で固定しているときは鍵と「自動に戻す」を出す。
class _LabelRow extends StatelessWidget {
  const _LabelRow({
    required this.label,
    required this.locked,
    required this.unlockKey,
    required this.onUnlock,
    this.unlockLabel,
  });

  final String label;
  final bool locked;
  final Key unlockKey;
  final VoidCallback? onUnlock;
  final String? unlockLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.labelMedium)),
        if (locked) ...[
          Tooltip(
            message: l10n.inspectorLockedTooltip,
            child: Icon(
              Icons.lock_outline,
              size: 14,
              color: theme.colorScheme.primary,
            ),
          ),
          TextButton(
            key: unlockKey,
            onPressed: onUnlock,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 6),
            ),
            child: Text(
              unlockLabel ?? l10n.inspectorBackToAuto,
              style: const TextStyle(fontSize: AppTheme.badgeSize),
            ),
          ),
        ],
      ],
    );
  }
}
