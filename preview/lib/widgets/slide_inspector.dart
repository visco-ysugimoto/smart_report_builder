import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.slideOnlyEdit,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.pageTitle,
              style: Theme.of(context).textTheme.labelMedium,
            ),
            const SizedBox(height: 4),
            TextField(
              key: const Key('inspector-title'),
              controller: _title,
              onChanged: (_) => _schedule(slideId),
              decoration: const InputDecoration(),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.findingBody,
              style: Theme.of(context).textTheme.labelMedium,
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
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('inspector-add-text'),
              onPressed: state.busy
                  ? null
                  : () => service.addFreeText(slideId: slideId),
              icon: const Icon(Icons.text_fields, size: 16),
              label: Text(l10n.addText),
            ),
            if (_selectedNote(state) case final note?) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: Key('inspector-delete-text:${note.elementId}'),
                onPressed: state.busy
                    ? null
                    : () => service.deleteFreeText(
                        textId: note.elementId,
                        slideId: slideId,
                      ),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: Text(l10n.deleteSelectedText),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              l10n.inspectorHelp,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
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
    final title = _title.text;
    final caption = _finding.text;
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

  PlacedElement? _selectedNote(AppState state) {
    final id = state.selectedFrameId;
    final elements = state.result?.elements;
    if (id == null || elements == null) return null;
    for (final element in elements) {
      if (element.elementId == id && element.roleId == 'note') return element;
    }
    return null;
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
      if (bindings is List) {
        for (final raw in bindings) {
          if (raw is Map &&
              raw['elementId'] == 'text-caption' &&
              raw['text'] is String) {
            caption = raw['text'] as String;
            break;
          }
        }
      }
      return _SlideInfo(title: '${slide['title'] ?? ''}', caption: caption);
    } on FormatException {
      return null;
    }
  }
}

class _SlideInfo {
  const _SlideInfo({required this.title, required this.caption});

  final String title;
  final String caption;
}
