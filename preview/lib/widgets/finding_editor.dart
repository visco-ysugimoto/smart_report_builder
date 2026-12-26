import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/l10n/labels.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/color_choice_field.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/slide_project.dart';
import 'package:smart_report_preview/widgets/token_chips.dart';

/// 右ペイン: 展開時の差し込みテンプレ（タイトル / 見解）。
///
/// 入力はデバウンスしてから Python へ送るので、タイピングのたびに IPC は走らない。
class _CaptionStyle {
  const _CaptionStyle({
    required this.id,
    required this.shown,
    required this.place,
    required this.fontPt,
    required this.borderColor,
  });

  final String id;
  final bool shown;
  final String place;
  final int fontPt;
  final String borderColor;
}

class FindingEditor extends StatefulWidget {
  const FindingEditor({super.key});

  @override
  State<FindingEditor> createState() => _FindingEditorState();
}

class _FindingEditorState extends State<FindingEditor> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _caption = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _captionFocus = FocusNode();
  Timer? _debounce;
  AppState? _state;
  String _seenTitle = '';
  String _seenCaption = '';

  @override
  void initState() {
    super.initState();
    _titleFocus.addListener(_onFocusChanged);
    _captionFocus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (!_titleFocus.hasFocus && !_captionFocus.hasFocus) {
      unawaited(_commit());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.stateOf(context);
    _state = state;
    if (state.titleTemplate != _seenTitle && _title.text == _seenTitle) {
      _title.text = state.titleTemplate;
    }
    if (state.captionTemplate != _seenCaption &&
        _caption.text == _seenCaption) {
      _caption.text = state.captionTemplate;
    }
    _seenTitle = state.titleTemplate;
    _seenCaption = state.captionTemplate;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _titleFocus.removeListener(_onFocusChanged);
    _captionFocus.removeListener(_onFocusChanged);
    final state = _state;
    final pending = _lastCommit;
    if (state != null &&
        pending != null &&
        identical(state.pendingTemplateEdit, pending)) {
      // 画面を閉じても、入力済みのテンプレートは反映する。
      scheduleMicrotask(() async {
        try {
          if (identical(state.pendingTemplateEdit, pending)) {
            await state.flushSlideEdit();
          }
        } catch (_) {
          // エラーは AppState に表示され、未反映の入力は保持される。
        }
      });
    }
    _title.dispose();
    _caption.dispose();
    _titleFocus.dispose();
    _captionFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final l10n = AppLocalizations.of(context);
    final caption = _captionStyle(state.projectJson);
    final slideId =
        state.selectedSlideId ?? firstSlideIdInProject(state.projectJson);
    final display = slideProjectValues(state.projectJson, slideId);
    final focus = inspectorFocus(state);
    final showTemplate = focus == InspectorFocus.template;
    final showCaption =
        focus == InspectorFocus.template || focus == InspectorFocus.caption;
    return SharedTokenPanel(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      selection: (slideId, state.selectedFrameId, focus),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showTemplate) ...[
              Row(
                children: [
                  const Icon(Icons.edit_note_outlined, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    l10n.findingTemplates,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const Key('finding-tokens'),
                  tilePadding: EdgeInsets.zero,
                  minTileHeight: 32,
                  visualDensity: VisualDensity.compact,
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  title: Text(
                    findingTokenLine(l10n),
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        findingTokenHelpText(l10n),
                        style: TextStyle(
                          fontSize: AppTheme.badgeSize,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                l10n.slideTitle,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 4),
              TextField(
                key: const Key('finding-title'),
                controller: _title,
                focusNode: _titleFocus,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: slideTitleHintText(l10n),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onChanged: (_) => _schedule(),
              ),
              TokenChips(
                controller: _title,
                focusNode: _titleFocus,
                tokens: titleTemplateTokens,
                label: l10n.slideTitle,
                onInserted: _schedule,
                l10n: l10n,
              ),
              if (display != null && display.title.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${l10n.currentDisplayPrefix}${display.title}',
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
            if (showCaption) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.captionLabel,
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                  Text(
                    l10n.useCaption,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Switch(
                    key: const Key('caption-shown'),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    value: caption.shown,
                    onChanged: state.busy
                        ? null
                        : (value) => service.setCaptionShown(value),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Expanded(
                child: TextField(
                  key: const Key('finding-caption'),
                  controller: _caption,
                  focusNode: _captionFocus,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: InputDecoration(hintText: captionHintText(l10n)),
                  onChanged: (_) => _schedule(),
                ),
              ),
              TokenChips(
                controller: _caption,
                focusNode: _captionFocus,
                tokens: captionTemplateTokens,
                label: l10n.captionLabel,
                onInserted: _schedule,
                l10n: l10n,
              ),
              if (display != null && display.caption.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${l10n.currentDisplayPrefix}${display.caption}',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                l10n.captionPlace,
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 2),
              SegmentedButton<String>(
                key: const Key('caption-place'),
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: [
                  ButtonSegment(value: 'below', label: Text(l10n.belowImage)),
                  ButtonSegment(value: 'above', label: Text(l10n.aboveImage)),
                ],
                selected: {caption.place},
                onSelectionChanged: state.busy
                    ? null
                    : (value) {
                        final next = value.first;
                        if (next != caption.place) {
                          service.setCaptionPlace(next);
                        }
                      },
              ),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.captionSize,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        const SizedBox(height: 2),
                        DropdownButtonFormField<int>(
                          key: Key('caption-size:${caption.fontPt}'),
                          initialValue: caption.fontPt,
                          isExpanded: true,
                          isDense: true,
                          decoration: const InputDecoration(isDense: true),
                          items: const [
                            DropdownMenuItem(value: 9, child: Text('9 pt')),
                            DropdownMenuItem(value: 10, child: Text('10 pt')),
                            DropdownMenuItem(value: 11, child: Text('11 pt')),
                            DropdownMenuItem(value: 12, child: Text('12 pt')),
                            DropdownMenuItem(value: 14, child: Text('14 pt')),
                            DropdownMenuItem(value: 16, child: Text('16 pt')),
                            DropdownMenuItem(value: 18, child: Text('18 pt')),
                            DropdownMenuItem(value: 22, child: Text('22 pt')),
                            DropdownMenuItem(value: 28, child: Text('28 pt')),
                            DropdownMenuItem(value: 36, child: Text('36 pt')),
                          ],
                          onChanged: state.busy
                              ? null
                              : (value) {
                                  if (value != null &&
                                      value != caption.fontPt) {
                                    service.setTextSize(
                                      textId: caption.id,
                                      size: value.toDouble(),
                                    );
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          l10n.boxBorderColor,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        const SizedBox(height: 2),
                        IgnorePointer(
                          ignoring: state.busy,
                          child: Opacity(
                            opacity: state.busy ? 0.5 : 1,
                            child: ColorChoiceField(
                              fieldKey: Key(
                                'caption-border:${caption.borderColor}',
                              ),
                              value: caption.borderColor,
                              allowNone: true,
                              onChanged: (value) {
                                if (value != caption.borderColor) {
                                  service.setTextBorder(
                                    textId: caption.id,
                                    color: value,
                                  );
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                l10n.autosaveHint,
                style: TextStyle(fontSize: AppTheme.badgeSize, color: scheme.onSurfaceVariant),
              ),
            ],
          ],
      ),
    );
  }

  _CaptionStyle _captionStyle(String? projectJson) {
    const fallback = _CaptionStyle(
      id: 'text-caption',
      shown: true,
      place: 'below',
      fontPt: 12,
      borderColor: 'none',
    );
    if (projectJson == null) return fallback;
    try {
      final decoded = decodeProjectJson(projectJson);
      if (decoded is! Map) return fallback;
      final found = _findCaption(decoded['contentMaster']);
      return found ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  _CaptionStyle? _findCaption(Object? node) {
    if (node is! Map) return null;
    final root = node['root'] ?? node;
    if (root is! Map) return null;
    if (root['kind'] == 'text' && root['roleId'] == 'caption') {
      final size = root['fontPt'];
      final font = size is num ? size.round() : 12;
      final border = root['borderColor']?.toString();
      final normalized = (border == null || border.isEmpty)
          ? 'none'
          : (border.toLowerCase() == 'none'
                ? 'none'
                : (border.startsWith('#')
                      ? border.toUpperCase()
                      : '#${border.toUpperCase()}'));
      const allowedBorders = {
        'none',
        '#000000',
        '#666666',
        '#FF0000',
        '#2F6BFF',
        '#2E7D32',
        '#EF6C00',
        '#6A1B9A',
      };
      return _CaptionStyle(
        id: root['id']?.toString() ?? 'text-caption',
        shown: root['shown'] != false,
        place: root['place'] == 'before' ? 'above' : 'below',
        fontPt: const {9, 10, 11, 12, 14, 16, 18, 22, 28, 36}.contains(font)
            ? font
            : 12,
        borderColor: allowedBorders.contains(normalized) ? normalized : 'none',
      );
    }
    final children = root['children'];
    if (children is List) {
      for (final child in children) {
        final found = _findCaption(child);
        if (found != null) return found;
      }
    }
    return null;
  }

  Future<void> Function()? _lastCommit;

  void _schedule() {
    _debounce?.cancel();
    final state = AppScope.stateOf(context);
    if (!state.hasOpenProject) return;
    final service = AppScope.serviceOf(context);
    final project = state.projectPath;
    final title = _title.text;
    final caption = _caption.text;
    late final Future<void> Function() commit;
    commit = () async {
      if (!identical(state.pendingTemplateEdit, commit)) return;
      _debounce?.cancel();
      state.pendingTemplateEdit = null;
      if (state.projectPath != project || !state.hasOpenProject) return;
      try {
        await service.setTemplates(
          title: title,
          caption: caption,
          propagateError: true,
        );
      } catch (_) {
        if (state.projectPath == project && state.hasOpenProject) {
          state.pendingTemplateEdit ??= commit;
        }
        rethrow;
      }
    };
    state.pendingTemplateEdit = commit;
    _lastCommit = commit;
    _debounce = Timer(const Duration(seconds: 1), _commit);
  }

  Future<void> _commit() async {
    final state = _state;
    if (state == null) return;
    if (_lastCommit == null ||
        !identical(state.pendingTemplateEdit, _lastCommit)) {
      return;
    }
    try {
      await state.flushSlideEdit();
    } catch (_) {
      // setTemplates がエラーを AppState に表示する。
    }
  }
}
