import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/formatted_slide_text.dart';
import 'package:smart_report_preview/widgets/image_border.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/slide_project.dart';
import 'package:smart_report_preview/widgets/token_chips.dart';

const _fonts = [
  'Yu Gothic',
  'Yu Gothic Medium',
  'Yu Gothic UI',
  'Meiryo',
  'Meiryo UI',
  'MS Gothic',
  'MS Mincho',
  'BIZ UDGothic',
  'BIZ UDMincho',
  'Arial',
  'Calibri',
];

const _propertyNames = {
  'font': 'フォント',
  'fontPt': '文字サイズ',
  'bold': '太字',
  'color': '文字色',
  'align': '揃え',
  'lineSpacing': '行間',
  'padding': '枠内余白',
  'gap': '画像との間隔',
  'heightMode': '枠の高さ',
  'height': '高さ',
  'rect': '位置・寸法',
  'adjustImages': '画像の調整',
};

String _num(num? value) {
  if (value == null) return '';
  final rounded = (value * 10).round() / 10;
  return rounded == rounded.roundToDouble()
      ? rounded.toInt().toString()
      : rounded.toStringAsFixed(1);
}

double? _parse(String source) {
  final buffer = StringBuffer();
  for (final code in source.trim().codeUnits) {
    if (code >= 0xFF10 && code <= 0xFF19) {
      buffer.writeCharCode(code - 0xFF10 + 0x30);
    } else if (code == 0xFF0E || code == 0x3002) {
      buffer.write('.');
    } else if (code == 0xFF0D || code == 0x2212) {
      buffer.write('-');
    } else {
      buffer.writeCharCode(code);
    }
  }
  final value = double.tryParse(buffer.toString());
  return value != null && value.isFinite ? value : null;
}

Map _map(Object? value) => value is Map ? value : const {};

class _Target {
  const _Target({
    required this.key,
    required this.name,
    required this.frame,
    this.format,
    this.text = '',
  });

  final String key;
  final String name;
  final SlideRect frame;
  final Map<String, dynamic>? format;
  final String text;
  bool get isImage => key.startsWith('image:');
}

class _Navigation {
  const _Navigation(this.project, this.slide, this.target);
  final String? project;
  final String slide;
  final String target;
}

/// 結果レイアウトと展開で共通の右ペイン。
class RightPaneTabs extends StatefulWidget {
  const RightPaneTabs({super.key, required this.child, this.master = false});

  final Widget child;
  final bool master;

  static _Navigation? _pending;

  @override
  State<RightPaneTabs> createState() => _RightPaneTabsState();
}

class _RightPaneTabsState extends State<RightPaneTabs> {
  int _tab = 0;
  String? _target;
  String? _scope;
  Object? _selection;
  bool _working = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    final pending = RightPaneTabs._pending;
    if (pending != null && !widget.master) {
      RightPaneTabs._pending = null;
      _tab = 2;
      _target = pending.target;
      _scope = 'slide';
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    SharedTokenPanel.bindContent(context, _showContent);
    final state = AppScope.stateOf(context);
    final selection = (
      state.projectPath,
      state.selectedSlideId,
      state.selectedFrameId,
      state.selectedPart,
    );
    if (_selection != null && _selection != selection) {
      final previous = _selection as (String?, String?, String?, SelectedPart);
      if (previous.$1 != state.projectPath) {
        _scope = null;
      }
      if (!_navigating) {
        _target = null;
      }
      _error = null;
    }
    _selection = selection;
  }

  bool _navigating = false;

  void _showContent() {
    if (mounted && _tab != 0) setState(() => _tab = 0);
  }

  String _slideId(AppState state) =>
      state.selectedSlideId ?? firstSlideIdInProject(state.projectJson) ?? '';

  List<_Target> _targets(LayoutResult? result) {
    if (result == null) return [];
    final list = <_Target>[];
    if (result.titleText != null && result.titleFrame != null) {
      list.add(
        _Target(
          key: 'title',
          name: 'タイトル',
          frame: result.titleFrame!,
          format: result.titleFormat,
          text: result.titleText!,
        ),
      );
    }
    for (final e in result.elements) {
      final text = e.renderedText ?? e.text ?? '';
      if (e.kind == 'text') {
        list.add(
          _Target(
            key: 'text:${e.elementId}',
            name: e.roleId == 'caption' ? '見解' : e.displayName,
            frame: e.frame,
            format: e.textFormat,
            text: text,
          ),
        );
      } else if (e.kind == 'image_frame') {
        if (e.labelFrame != null) {
          list.add(
            _Target(
              key: 'heading:${e.elementId}',
              name: '${e.displayName}の見出し',
              frame: e.labelFrame!,
              format: e.textFormat,
              text: text,
            ),
          );
        }
        list.add(
          _Target(
            key: 'image:${e.elementId}',
            name: '${e.displayName}（画像枠）',
            frame: e.frame,
          ),
        );
      }
    }
    return list;
  }

  String? _defaultTarget(AppState state, List<_Target> targets) {
    final keys = {for (final t in targets) t.key};
    final id = state.selectedFrameId;
    if (id != null) {
      if (keys.contains('text:$id')) return 'text:$id';
      if (state.selectedPart == SelectedPart.heading &&
          keys.contains('heading:$id')) {
        return 'heading:$id';
      }
      if (keys.contains('image:$id')) {
        return _tab == 1 && keys.contains('heading:$id')
            ? 'heading:$id'
            : 'image:$id';
      }
    }
    for (final e in state.result?.elements ?? const <PlacedElement>[]) {
      if (e.kind == 'text' && e.roleId == 'caption') {
        return 'text:${e.elementId}';
      }
    }
    return targets.isEmpty ? null : targets.first.key;
  }

  ({Map slide, Map master, int count}) _settings(AppState state) {
    final json = state.projectJson;
    if (json == null) return (slide: const {}, master: const {}, count: 1);
    try {
      final project = _map(decodeProjectJson(json));
      final slides = project['slides'];
      if (slides is List && slides.isNotEmpty) {
        final id = _slideId(state);
        for (final raw in slides) {
          final item = _map(raw);
          if ('${item['id']}' == id) {
            final layoutId = item['layoutId'];
            Map master = _map(project['contentMaster']);
            for (final layout in (project['layouts'] as List? ?? const [])) {
              if (_map(layout)['id'] == layoutId) {
                master = _map(_map(layout)['contentMaster']);
              }
            }
            return (
              slide: _map(_map(item['slide'])['textFormats']),
              master: _map(master['textFormats']),
              count: slides
                  .where((s) => _map(s)['layoutId'] == layoutId)
                  .length,
            );
          }
        }
      }
      return (
        slide: _map(_map(project['slide'])['textFormats']),
        master: _map(_map(project['contentMaster'])['textFormats']),
        count: 1,
      );
    } on FormatException {
      return (slide: const {}, master: const {}, count: 1);
    }
  }

  String _currentScope(AppState state) {
    if (_scope != null) return _scope!;
    if (widget.master) return 'layout';
    return state.editAllSlides ? 'layout' : 'slide';
  }

  String _errorText(Object error) =>
      error is FormatException ? error.message : error.toString();

  Future<void> _apply(
    String target,
    Map<String, Object?> changes, {
    bool reset = false,
  }) async {
    if (_working) return;
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    if (!state.hasOpenProject) return;
    final slide = _slideId(state);
    final project = state.projectPath;
    var scope = _currentScope(state);
    setState(() {
      _working = true;
      _error = null;
      _message = null;
    });
    try {
      Map<String, Object?> request() => {
        'slide': slide,
        'target': target,
        'scope': scope,
        'action': reset ? 'reset' : 'set',
        'changes': changes,
      };
      var data = await service.textFormat(request());
      while (data['needsConfirmation'] == true) {
        if (!mounted || state.projectPath != project) return;
        final choice = await _confirm(data, scope, slide);
        if (choice == null || choice == 'cancel') {
          if (mounted) setState(() => _message = '変更を取り消しました。元の配置を保持しています');
          return;
        }
        if (state.projectPath != project) return;
        if (choice == 'slide') {
          final previous = data['impacts'] as List? ?? const [];
          scope = 'slide';
          data = await service.textFormat(request());
          if (data['needsConfirmation'] == true) {
            final local = data['impacts'] as List? ?? const [];
            final shown = previous
                .where((item) => _map(item)['slideId'] == slide)
                .toList();
            if (_same(local, shown)) {
              data = await service.textFormat({
                ...request(),
                'approved': data['signature'],
              });
            }
          }
          if (mounted) setState(() => _scope = 'slide');
        } else {
          data = await service.textFormat({
            ...request(),
            'approved': data['signature'],
          });
        }
      }
      if (!mounted) return;
      final protected = (data['protected'] as List? ?? const []).join('、');
      final applied = data['applied'] as List? ?? const [];
      setState(() {
        _message = [
          '${applied.length}ページに適用しました',
          if (protected.isNotEmpty) '個別修正を保持：$protectedページ',
        ].join('\n');
      });
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  bool _same(Object? a, Object? b) {
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_same(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  String _rectText(Object? value) {
    final r = _map(value);
    return 'X ${_num(r['x'] as num?)}、Y ${_num(r['y'] as num?)}、'
        '${_num(r['width'] as num?)} × ${_num(r['height'] as num?)} pt';
  }

  Future<String?> _confirm(
    Map<String, dynamic> data,
    String scope,
    String slide,
  ) {
    final impacts = data['impacts'] as List? ?? const [];
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('format-impact-dialog'),
        title: const Text('画像への影響を確認'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('この変更は次のページの画像に影響します。画像の縦横比は保たれ、トリミングは行いません。'),
                const SizedBox(height: 12),
                for (final raw in impacts) ...[
                  Text(
                    '${_map(raw)['page']}ページ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final image
                      in (_map(raw)['images'] as List? ?? const []))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${_map(image)['name']}：'
                        '${_num(_map(image)['scalePercent'] as num?)}%\n'
                        '変更前 ${_rectText(_map(image)['before'])}\n'
                        '変更後 ${_rectText(_map(image)['after'])}',
                      ),
                    ),
                  for (final overlap
                      in (_map(raw)['overlaps'] as List? ?? const []))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '文章枠が「${_map(overlap)['imageName']}」の画像と重なります',
                      ),
                    ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('format-impact-cancel'),
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('キャンセル'),
          ),
          if (scope == 'layout')
            OutlinedButton(
              key: const Key('format-impact-slide'),
              onPressed: () => Navigator.pop(context, 'slide'),
              child: const Text('このページだけ適用'),
            ),
          FilledButton(
            key: const Key('format-impact-apply'),
            onPressed: () => Navigator.pop(context, 'apply'),
            child: Text(scope == 'layout' ? '同じ型に適用' : 'このページに適用'),
          ),
        ],
      ),
    );
  }

  Future<void> _check() async {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    if (!state.hasOpenProject || _working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    Map<String, dynamic>? data;
    try {
      data = await service.textFormat({'action': 'check'});
    } catch (error) {
      if (mounted) setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
    if (data == null || !mounted) return;
    final issues = data['issues'] as List? ?? const [];
    final pages = {for (final issue in issues) _map(issue)['slideId']};
    final selected = await showDialog<Map>(
      context: context,
      builder: (context) => AlertDialog(
        key: const Key('format-check-dialog'),
        title: const Text('全ページの収まり確認'),
        content: SizedBox(
          width: 560,
          height: issues.isEmpty ? 80 : 420,
          child: issues.isEmpty
              ? Text('全${data!['pages']}ページで、差し込み後の文章は枠に収まっています。')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '全${data!['pages']}ページ中、${pages.length}ページに確認が必要な箇所があります。'
                      '文字の縮小や文章の省略は行っていません。',
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.separated(
                        itemCount: issues.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final issue = _map(issues[index]);
                          return ListTile(
                            key: Key('format-issue:$index'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            title: Text(
                              '${issue['page']}ページ　${issue['name']}'
                              '${issue['individual'] == true ? '（個別修正あり）' : ''}',
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final message
                                    in (issue['messages'] as List? ?? const []))
                                  Text('$message'),
                                const SizedBox(height: 2),
                                Text(
                                  '${issue['text']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            trailing: const Text('このページを調整'),
                            onTap: () => Navigator.pop(context, issue),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('閉じる'),
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      await _goTo(selected);
    }
  }

  Future<void> _goTo(Map issue) async {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final slide = '${issue['slideId']}';
    final target = '${issue['target']}';
    _navigating = true;
    try {
      await service.activateSlide(slide);
      if (!mounted || _slideId(state) != slide) return;
      final kind = target.split(':').first;
      final id = target.contains(':')
          ? target.substring(target.indexOf(':') + 1)
          : null;
      if (kind == 'title') {
        state.selectFrame(null);
      } else if (kind == 'heading') {
        state.selectFrame(id, part: SelectedPart.heading);
      } else {
        state.selectFrame(id);
      }
      if (widget.master && state.slideCount > 1) {
        // 結果レイアウトは1枚目を型として扱うため、個別ページは展開画面で開く。
        final project = _map(decodeProjectJson(state.projectJson ?? '{}'));
        final slides = project['slides'] as List? ?? const [];
        if (slides.isNotEmpty && '${_map(slides.first)['id']}' != slide) {
          RightPaneTabs._pending = _Navigation(
            state.projectPath,
            slide,
            target,
          );
          state.reach(WorkflowStep.expand);
          state.setStep(WorkflowStep.expand);
          return;
        }
      }
      setState(() {
        _target = target;
        _scope = 'slide';
        _tab = 2;
        _message = '${issue['page']}ページの「${issue['name']}」を、このページだけで調整できます';
        _selection = (
          state.projectPath,
          state.selectedSlideId,
          state.selectedFrameId,
          state.selectedPart,
        );
      });
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _navigating = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return ImageBorderScope(
      master: widget.master,
      child: Theme(
        data: theme.copyWith(
          visualDensity: VisualDensity.compact,
          inputDecorationTheme: theme.inputDecorationTheme.copyWith(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 10,
            ),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (final (index, id, label) in const [
                  (0, 'content', '内容'),
                  (1, 'format', '書式'),
                  (2, 'placement', '配置'),
                ])
                  Expanded(
                    child: InkWell(
                      key: Key('right-pane-tab:$id'),
                      onTap: () async {
                        if (_tab == index) return;
                        FocusManager.instance.primaryFocus?.unfocus();
                        try {
                          await state.flushSlideEdit();
                        } catch (_) {
                          return;
                        }
                        if (mounted) {
                          setState(() {
                            _tab = index;
                            _error = null;
                          });
                        }
                      },
                      child: Container(
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: _tab == index
                                  ? scheme.primary
                                  : scheme.outlineVariant,
                              width: _tab == index ? 2 : 1,
                            ),
                          ),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontWeight: _tab == index
                                ? FontWeight.w700
                                : FontWeight.w400,
                            color: _tab == index
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Offstage(
                      offstage: _tab != 0,
                      child: ExcludeFocus(
                        excluding: _tab != 0,
                        child: SingleChildScrollView(
                          key: const Key('right-pane-content'),
                          primary: false,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              widget.child,
                              if (state.result != null)
                                ..._contentExtras(state),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_tab != 0)
                    Positioned.fill(
                      child: SingleChildScrollView(
                        key: Key('right-pane-scroll:$_tab'),
                        primary: false,
                        child: AbsorbPointer(
                          absorbing: state.busy || _working,
                          child: ExcludeFocus(
                            excluding: state.busy || _working,
                            child: _settingsPanel(state),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _error!,
                  key: const Key('format-error'),
                  style: TextStyle(color: scheme.error, fontSize: 12),
                ),
              ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              key: const Key('format-check-all'),
              onPressed: state.hasOpenProject && !state.busy && !_working
                  ? _check
                  : null,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              icon: const Icon(Icons.fact_check_outlined, size: 16),
              label: const Text(
                '全ページの収まりを確認',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _contentExtras(AppState state) {
    final result = state.result!;
    final focus = inspectorFocus(state);
    final slide = _slideId(state);
    final images = result.elements
        .where((e) => e.kind == 'image_frame')
        .toList();
    final texts = _targets(result).where((t) => !t.isImage).toList();
    final scheme = Theme.of(context).colorScheme;
    return [
      if (images.isNotEmpty &&
          focus != InspectorFocus.image &&
          focus != InspectorFocus.heading) ...[
        const SizedBox(height: 12),
        Text('見出し', style: Theme.of(context).textTheme.labelLarge),
        for (final image in images)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _HeadingInput(
              key: ValueKey('content-heading:$slide:${image.elementId}'),
              image: image,
              slideId: slide,
            ),
          ),
      ],
      const SizedBox(height: 12),
      Container(
        key: const Key('right-pane-full-text'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('差し込み後の全文', style: Theme.of(context).textTheme.labelLarge),
            for (final target in texts) ...[
              const SizedBox(height: 8),
              Text(
                target.name,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              SelectableText(
                target.text.isEmpty ? '（空欄）' : target.text,
                key: Key('full-text:${target.key}'),
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
              if (target.format?['overflow'] == true)
                Text(
                  '枠に収まっていません。全文はこの欄で確認できます。',
                  style: TextStyle(fontSize: 12, color: scheme.error),
                ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
    ];
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: Text(text, style: Theme.of(context).textTheme.labelMedium),
  );

  Widget _dropdown<T>({
    required String id,
    required T value,
    required List<(T, String)> items,
    required ValueChanged<T>? onChanged,
  }) {
    return DropdownButtonFormField<T>(
      key: ValueKey('$id:$value'),
      initialValue: value,
      isExpanded: true,
      isDense: true,
      decoration: const InputDecoration(isDense: true),
      items: [
        for (final item in items)
          DropdownMenuItem<T>(
            value: item.$1,
            child: Text(item.$2, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged == null
          ? null
          : (next) {
              if (next != null) onChanged(next);
            },
    );
  }

  Widget _settingsPanel(AppState state) {
    final all = _targets(state.result);
    final targets = _tab == 1 ? all.where((t) => !t.isImage).toList() : all;
    if (targets.isEmpty) {
      return const Text('編集できる枠がありません');
    }
    var selectedKey = _target ?? _defaultTarget(state, all);
    if (_tab == 1 && selectedKey != null && selectedKey.startsWith('image:')) {
      final heading = 'heading:${selectedKey.substring(6)}';
      selectedKey = targets.any((t) => t.key == heading)
          ? heading
          : targets.first.key;
    }
    final target = targets.firstWhere(
      (t) => t.key == selectedKey,
      orElse: () => targets.first,
    );
    final settings = _settings(state);
    final scope = _currentScope(state);
    final local = _map(settings.slide[target.key]);
    final shared = _map(settings.master[target.key]);
    final effective = {...shared, ...local};
    // 短い更新のたびに入力欄を灰色にすると点滅して見えるため、
    // 表示は保ったまま操作だけを止める。
    final enabled = state.hasOpenProject;
    final scheme = Theme.of(context).colorScheme;
    final identity = '${_slideId(state)}:${target.key}:$scope';

    void apply(Map<String, Object?> changes) {
      unawaited(_apply(target.key, changes));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('対象', style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        _dropdown<String>(
          id: 'format-target',
          value: target.key,
          items: [for (final t in targets) (t.key, t.name)],
          onChanged: (value) => setState(() {
            _target = value;
            _message = null;
            _error = null;
          }),
        ),
        _label('適用範囲'),
        _dropdown<String>(
          id: 'format-scope',
          value: scope,
          items: [
            ('slide', 'このページだけ'),
            ('layout', '同じ型の全ページ（${settings.count}）'),
          ],
          onChanged: (value) => setState(() {
            _scope = value;
            _message = null;
          }),
        ),
        if (local.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'このページの個別修正：'
              '${{for (final key in local.keys) _propertyNames[key] ?? '$key'}.join('、')}'
              '${scope == 'layout' ? '\n一括変更でも、このページの個別修正を保持します。' : ''}',
              key: const Key('format-individual-note'),
              style: TextStyle(fontSize: 12, color: scheme.primary),
            ),
          ),
        if (_tab == 1) ..._formatControls(target, enabled, identity, apply),
        if (_tab == 2)
          ..._placementControls(
            state,
            target,
            effective,
            enabled,
            identity,
            apply,
          ),
        const SizedBox(height: 12),
        if (scope == 'slide' && local.isNotEmpty)
          TextButton(
            key: const Key('format-reset-slide'),
            onPressed: enabled
                ? () => _apply(target.key, const {}, reset: true)
                : null,
            child: const Text('このページの個別修正を解除'),
          ),
        if (scope == 'layout' && shared.isNotEmpty)
          TextButton(
            key: const Key('format-reset-layout'),
            onPressed: enabled
                ? () => _apply(target.key, const {}, reset: true)
                : null,
            child: const Text('共通設定を初期状態に戻す'),
          ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _message!,
              key: const Key('format-message'),
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }

  List<Widget> _formatControls(
    _Target target,
    bool enabled,
    String identity,
    void Function(Map<String, Object?>) apply,
  ) {
    final f = target.format ?? const <String, dynamic>{};
    final font = f['font'] as String? ?? 'Yu Gothic';
    final fonts = [if (!_fonts.contains(font)) font, ..._fonts];
    final color = (f['color'] as String? ?? '#000000').toUpperCase();
    return [
      _label('フォント'),
      _dropdown<String>(
        id: 'format-font',
        value: font,
        items: [for (final name in fonts) (name, name)],
        onChanged: enabled ? (v) => apply({'font': v}) : null,
      ),
      _label('文字サイズ'),
      _NumberField(
        key: ValueKey('size:$identity'),
        id: 'format-size',
        value: (f['fontPt'] as num?)?.toDouble() ?? 16,
        suffix: 'pt',
        min: 4,
        max: 200,
        enabled: enabled,
        onSubmit: (v) => apply({'fontPt': v}),
      ),
      const SizedBox(height: 4),
      SwitchListTile(
        key: const Key('format-bold'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('太字'),
        value: f['bold'] == true,
        onChanged: enabled ? (v) => apply({'bold': v}) : null,
      ),
      _label('文字色'),
      _ColorInput(
        key: ValueKey('color:$identity'),
        value: color,
        enabled: enabled,
        onSubmit: (v) => apply({'color': v}),
      ),
      _label('揃え'),
      _dropdown<String>(
        id: 'format-align',
        value: f['align'] as String? ?? 'left',
        items: const [
          ('left', '左揃え'),
          ('center', '中央揃え'),
          ('right', '右揃え'),
          ('justify', '両端揃え'),
        ],
        onChanged: enabled ? (v) => apply({'align': v}) : null,
      ),
      _label('行間'),
      _NumberField(
        key: ValueKey('line:$identity'),
        id: 'format-line-spacing',
        value: (f['lineSpacing'] as num?)?.toDouble() ?? 1.25,
        suffix: '倍',
        min: 0.8,
        max: 4,
        enabled: enabled,
        onSubmit: (v) => apply({'lineSpacing': v}),
      ),
      if (f['overflow'] == true)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            '文章が枠に収まっていません。「配置」で枠を広げるか、文字サイズを調整してください。',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ),
    ];
  }

  double _currentGap(AppState state, _Target target, Map effective) {
    if (effective['gap'] is num) return (effective['gap'] as num).toDouble();
    final frame = target.frame;
    final result = state.result;
    if (result == null) return 0;
    var images = result.elements.where((e) => e.kind == 'image_frame').toList();
    if (target.key.startsWith('heading:')) {
      final id = target.key.substring(8);
      images = images.where((e) => e.elementId == id).toList();
    }
    double? best;
    for (final image in images) {
      final r = pictureBox(image);
      final below = r.y - (frame.y + frame.height);
      final above = frame.y - (r.y + r.height);
      final distance = below >= -0.5
          ? below
          : above >= -0.5
          ? above
          : 0.0;
      if (best == null || distance.abs() < best.abs()) best = distance;
    }
    return (best ?? 0).clamp(0, 500).toDouble();
  }

  List<Widget> _placementControls(
    AppState state,
    _Target target,
    Map effective,
    bool enabled,
    String identity,
    void Function(Map<String, Object?>) apply,
  ) {
    final frame = target.frame;
    final f = target.format ?? const <String, dynamic>{};
    final padding = [
      for (final v in (f['padding'] as List? ?? const [0, 0, 0, 0]))
        (v as num).toDouble(),
    ];
    final mode = effective['heightMode'] as String? ?? 'fixed';
    final adjust = effective['adjustImages'] == true;
    final result = state.result;
    return [
      if (!target.isImage) ...[
        _label('枠内余白（pt）'),
        _GroupInput(
          key: ValueKey('padding:$identity'),
          id: 'placement-padding',
          labels: const ['左', '上', '右', '下'],
          values: padding,
          min: const [0, 0, 0, 0],
          enabled: enabled,
          button: '余白を適用',
          onSubmit: (v) => apply({'padding': v}),
        ),
        _label('画像との間隔'),
        _NumberField(
          key: ValueKey('gap:$identity'),
          id: 'placement-gap',
          value: _currentGap(state, target, effective),
          suffix: 'pt',
          min: 0,
          max: 500,
          enabled: enabled,
          onSubmit: (v) => apply({'gap': v}),
        ),
        _label('枠の高さ'),
        _dropdown<String>(
          id: 'placement-height-mode',
          value: mode,
          items: const [('auto', '自動（文章に合わせる）'), ('fixed', '固定')],
          onChanged: enabled
              ? (v) => apply(
                  v == 'auto'
                      ? {'heightMode': 'auto'}
                      : {
                          'heightMode': 'fixed',
                          'height': frame.height < 4 ? 4.0 : frame.height,
                        },
                )
              : null,
        ),
        if (mode == 'fixed') ...[
          const SizedBox(height: 6),
          _NumberField(
            key: ValueKey('height:$identity'),
            id: 'placement-height',
            value: frame.height,
            suffix: 'pt',
            min: 4,
            max: 3000,
            enabled: enabled,
            onSubmit: (v) => apply({'height': v, 'heightMode': 'fixed'}),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '現在の高さ：${_num(frame.height)} pt',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        if (!target.key.startsWith('heading:'))
          CheckboxListTile(
            key: const Key('placement-adjust-images'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: adjust,
            title: const Text('文章枠に合わせて画像を調整', style: TextStyle(fontSize: 13)),
            subtitle: const Text(
              '画像を変更する前に影響を確認します',
              style: TextStyle(fontSize: 11),
            ),
            onChanged: enabled
                ? (v) => apply({'adjustImages': v ?? false})
                : null,
          ),
      ],
      _label('位置・寸法（pt）'),
      _GroupInput(
        key: ValueKey('rect:$identity'),
        id: 'placement-rect',
        labels: const ['X', 'Y', '幅', '高さ'],
        values: [frame.x, frame.y, frame.width, frame.height],
        min: const [0, 0, 4, 4],
        enabled: enabled,
        button: '位置・寸法を適用',
        onSubmit: (v) {
          final changes = <String, Object?>{
            'rect': {'x': v[0], 'y': v[1], 'width': v[2], 'height': v[3]},
          };
          if (!target.isImage &&
              mode == 'auto' &&
              (v[3] - frame.height).abs() < 0.11) {
            changes['heightMode'] = 'auto';
          }
          apply(changes);
        },
      ),
      if (result != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'スライド：${_num(result.slideWidthPt)} × ${_num(result.slideHeightPt)} pt',
            style: const TextStyle(fontSize: 12),
          ),
        ),
      if (target.isImage) ..._imageInfo(state, target),
    ];
  }

  List<Widget> _imageInfo(AppState state, _Target target) {
    final id = target.key.substring(6);
    for (final e in state.result?.elements ?? const <PlacedElement>[]) {
      if (e.kind == 'image_frame' && e.elementId == id) {
        final image = pictureBox(e);
        return [
          const SizedBox(height: 8),
          Text(
            '画像の表示寸法：${_num(image.width)} × ${_num(image.height)} pt\n'
            '画像は縦横比を保って枠内に表示します。',
            style: const TextStyle(fontSize: 12),
          ),
          ImageBorderControls(
            key: ValueKey(
              'placement-border:${state.projectPath}:${_slideId(state)}:$id:$_scope',
            ),
            image: e,
            initialScope: _currentScope(state),
          ),
        ];
      }
    }
    return [];
  }
}

class _NumberField extends StatefulWidget {
  const _NumberField({
    super.key,
    required this.id,
    required this.value,
    required this.suffix,
    required this.min,
    required this.max,
    required this.enabled,
    required this.onSubmit,
  });

  final String id;
  final double value;
  final String suffix;
  final double min;
  final double max;
  final bool enabled;
  final ValueChanged<double> onSubmit;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: _num(widget.value),
  );
  final FocusNode _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _submit();
    });
  }

  @override
  void didUpdateWidget(covariant _NumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_focus.hasFocus) {
      _controller.text = _num(widget.value);
      _error = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    if (!widget.enabled) return;
    if (_controller.text.trim() == _num(widget.value)) {
      if (_error != null) setState(() => _error = null);
      return;
    }
    final value = _parse(_controller.text);
    if (value == null || value < widget.min || value > widget.max) {
      setState(() {
        _error = '${_num(widget.min)}〜${_num(widget.max)}の数値を入力してください';
      });
      return;
    }
    setState(() => _error = null);
    widget.onSubmit(value);
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: Key(widget.id),
      controller: _controller,
      focusNode: _focus,
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        isDense: true,
        suffixText: widget.suffix,
        errorText: _error,
        errorMaxLines: 2,
      ),
      onSubmitted: (_) => _submit(),
      onTapOutside: (_) => _focus.unfocus(),
    );
  }
}

class _GroupInput extends StatefulWidget {
  const _GroupInput({
    super.key,
    required this.id,
    required this.labels,
    required this.values,
    required this.min,
    required this.enabled,
    required this.button,
    required this.onSubmit,
  });

  final String id;
  final List<String> labels;
  final List<double> values;
  final List<double> min;
  final bool enabled;
  final String button;
  final ValueChanged<List<double>> onSubmit;

  @override
  State<_GroupInput> createState() => _GroupInputState();
}

class _GroupInputState extends State<_GroupInput> {
  late final List<TextEditingController> _controllers = [
    for (final value in widget.values) TextEditingController(text: _num(value)),
  ];
  String? _error;

  @override
  void didUpdateWidget(covariant _GroupInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (var i = 0; i < widget.values.length; i++) {
      if (oldWidget.values[i] != widget.values[i]) {
        _controllers[i].text = _num(widget.values[i]);
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final values = <double>[];
    for (var i = 0; i < _controllers.length; i++) {
      final text = _controllers[i].text;
      // 表示上の丸めで、触っていない座標が変わらないようにする。
      final value = text.trim() == _num(widget.values[i])
          ? widget.values[i]
          : _parse(text);
      if (value == null || value < widget.min[i]) {
        setState(() {
          _error = '${widget.labels[i]}は${_num(widget.min[i])}以上の数値を入力してください';
        });
        return;
      }
      values.add(value);
    }
    setState(() => _error = null);
    widget.onSubmit(values);
  }

  Widget _field(int i) => Expanded(
    child: TextField(
      key: Key('${widget.id}:$i'),
      controller: _controllers[i],
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(isDense: true, labelText: widget.labels[i]),
      onSubmitted: (_) => _submit(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [_field(0), const SizedBox(width: 6), _field(1)]),
        const SizedBox(height: 8),
        Row(children: [_field(2), const SizedBox(width: 6), _field(3)]),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 6),
        OutlinedButton(
          key: Key('${widget.id}:apply'),
          onPressed: widget.enabled ? _submit : null,
          child: Text(widget.button),
        ),
      ],
    );
  }
}

class _ColorInput extends StatefulWidget {
  const _ColorInput({
    super.key,
    required this.value,
    required this.enabled,
    required this.onSubmit,
  });

  final String value;
  final bool enabled;
  final ValueChanged<String> onSubmit;

  @override
  State<_ColorInput> createState() => _ColorInputState();
}

class _ColorInputState extends State<_ColorInput> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );
  String? _error;

  @override
  void didUpdateWidget(covariant _ColorInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _controller.text = widget.value;
      _error = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    var value = _controller.text.trim().toUpperCase();
    if (!value.startsWith('#')) value = '#$value';
    if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(value)) {
      setState(() => _error = '#RRGGBB の形式で入力してください');
      return;
    }
    setState(() => _error = null);
    if (value != widget.value) widget.onSubmit(value);
  }

  @override
  Widget build(BuildContext context) {
    const colors = [
      '#000000',
      '#FFFFFF',
      '#666666',
      '#FF0000',
      '#2F6BFF',
      '#2E7D32',
      '#EF6C00',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final color in colors)
              Tooltip(
                message: color,
                child: InkWell(
                  key: Key('format-color:$color'),
                  onTap: widget.enabled
                      ? () {
                          if (color != widget.value) widget.onSubmit(color);
                        }
                      : null,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: FormattedSlideText.colorOf(color),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: color == widget.value
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outline,
                        width: color == widget.value ? 2.5 : 1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Focus(
          onFocusChange: (focused) {
            if (!focused && widget.enabled) _submit();
          },
          child: TextField(
            key: const Key('format-color-input'),
            controller: _controller,
            enabled: widget.enabled,
            decoration: InputDecoration(
              isDense: true,
              errorText: _error,
              errorMaxLines: 2,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ),
      ],
    );
  }
}

class _HeadingInput extends StatefulWidget {
  const _HeadingInput({super.key, required this.image, required this.slideId});

  final PlacedElement image;
  final String slideId;

  @override
  State<_HeadingInput> createState() => _HeadingInputState();
}

class _HeadingInputState extends State<_HeadingInput> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.image.text ?? '',
  );
  final FocusNode _focus = FocusNode();
  late String _committed = widget.image.text ?? '';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _HeadingInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.image.text ?? '';
    if (oldWidget.image.text != widget.image.text) {
      if (_controller.text == _committed || !_focus.hasFocus) {
        _controller.text = next;
      }
      _committed = next;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final value = _controller.text;
    if (value == _committed) return;
    _committed = value;
    final service = AppScope.serviceOf(context);
    final state = AppScope.stateOf(context);
    final id = widget.image.elementId;
    final slide = widget.slideId;
    unawaited(() async {
      await state.flushSlideEdit();
      await service.setHeading(frameId: id, text: value, slideId: slide);
    }());
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: Key('content-heading:${widget.image.elementId}'),
          controller: _controller,
          focusNode: _focus,
          decoration: InputDecoration(
            isDense: true,
            labelText: '${widget.image.displayName}の見出し',
          ),
          onSubmitted: (_) => _commit(),
        ),
        TokenChips(
          controller: _controller,
          focusNode: _focus,
          tokens: titleTemplateTokens,
          label: '${widget.image.displayName}の見出し',
          onInserted: _commit,
          secondary: true,
          l10n: AppLocalizations.of(context),
          appendIfNoSelection: true,
        ),
      ],
    );
  }
}
