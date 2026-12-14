import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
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
  Timer? _debounce;
  String? _appliedSlideId;
  String? _appliedProject;
  String? _modelTitle;
  String? _modelFinding;
  Future<void> Function()? _lastCommit;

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
    final scheme = Theme.of(context).colorScheme;
    final japanese = Localizations.localeOf(context).languageCode == 'ja';
    final info = _findSlide(state.projectJson, slideId);
    final multi = state.slideCount > 1 && state.step == WorkflowStep.expand;
    final allSlides = multi && state.editAllSlides;
    final frameId = state.selectedFrameId;
    final focus = inspectorFocus(state);
    final showTemplate = focus == InspectorFocus.template;
    final showFinding =
        focus == InspectorFocus.template || focus == InspectorFocus.caption;
    final busy = state.busy;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (multi)
              SegmentedButton<bool>(
                key: const Key('inspector-scope'),
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(japanese ? 'このスライドだけ' : 'This slide'),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(
                      japanese ? '同じ型の全スライド' : 'All slides of this layout',
                    ),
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
            if (showTemplate) ...[
              const SizedBox(height: 14),
              _LabelRow(
                label: l10n.pageTitle,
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
                onChanged: (_) => _schedule(slideId),
                decoration: const InputDecoration(),
              ),
            ],
            if (showFinding) ...[
              const SizedBox(height: 14),
              _LabelRow(
                label: l10n.findingBody,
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
                  onChanged: (_) => _schedule(slideId),
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(),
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
                label: japanese
                    ? 'この枠の見出しは個別に固定'
                    : 'Heading fixed on this slide',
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
                label: japanese
                    ? '拡大範囲は個別に調整済み'
                    : 'Zoom region adjusted on this slide',
                locked: true,
                unlockLabel: japanese ? '1 枚目に合わせる' : 'Match slide 1',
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
                    ? (japanese
                          ? 'タイトルと見解はテンプレートとして同じ型の全ページへ反映します。{comment} などの変数が使えます。手で固定したページは変わりません。見出し・拡大範囲・枠の大きさも全ページに書きます。'
                          : 'Title and finding are saved as templates for every page of this layout. Variables such as {comment} work. Pages you fixed by hand keep their text. Headings, zoom regions and frame sizes apply to every page.')
                    : l10n.inspectorHelp,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              if (multi) ...[
                const SizedBox(height: 6),
                Text(
                  key: const Key('inspector-shared-note'),
                  japanese
                      ? '全スライド共通: 画像枠の役割、説明枠の位置と縦幅、文字のサイズと色、追加テキストの位置。'
                      : 'Shared by all slides: frame roles, caption position and height, text size and color, added text position.',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ],
        ),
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

  String? _firstSlideId(String? json) {
    if (json == null) return null;
    try {
      final decoded = jsonDecode(json);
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
      final decoded = jsonDecode(json);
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
    final japanese = Localizations.localeOf(context).languageCode == 'ja';
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.labelMedium)),
        if (locked) ...[
          Tooltip(
            message: japanese
                ? '手で書いた内容です。再展開しても画像についていき、テンプレートで書き直しません。'
                : 'Edited by hand. Follows its image on re-expand and is not rewritten by templates.',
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
              unlockLabel ?? (japanese ? '自動に戻す' : 'Back to auto'),
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ],
      ],
    );
  }
}
