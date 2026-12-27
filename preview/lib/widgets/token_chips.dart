import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/l10n/labels.dart';

/// 各入力欄の `{name}` 挿入チップ。
/// [SharedTokenPanel] の中では、右ペイン上部の共通欄に登録される。
class TokenChips extends StatefulWidget {
  const TokenChips({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.tokens,
    required this.onInserted,
    required this.l10n,
    this.appendIfNoSelection = false,
    this.label = '',
    this.secondary = false,
  });

  /// 内容タブに追加した見出し欄。既定の差し込み先はタイトルや見解を優先する。
  final bool secondary;

  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> tokens;
  final VoidCallback onInserted;
  final AppLocalizations l10n;
  final bool appendIfNoSelection;
  final String label;

  static bool isComposing(TextEditingController controller) {
    final range = controller.value.composing;
    return range.isValid && !range.isCollapsed;
  }

  @override
  State<TokenChips> createState() => _TokenChipsState();
}

class _TokenChipsState extends State<TokenChips>
    with AutomaticKeepAliveClientMixin<TokenChips> {
  _SharedTokenPanelState? _panel;

  TextEditingController get controller => widget.controller;
  FocusNode get focusNode => widget.focusNode;
  List<String> get tokens => widget.tokens;
  VoidCallback get onInserted => widget.onInserted;
  AppLocalizations get l10n => widget.l10n;
  bool get appendIfNoSelection => widget.appendIfNoSelection;

  @override
  bool get wantKeepAlive => _panel != null;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_focused);
  }

  void _focused() {
    if (widget.focusNode.hasFocus) {
      _panel?._activate(this);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final panel = context
        .dependOnInheritedWidgetOfExactType<_SharedTokenScope>()
        ?.panel;
    if (!identical(panel, _panel)) {
      _panel?._unregister(this);
      _panel = panel;
      _panel?._register(this);
      updateKeepAlive();
    }
  }

  @override
  void didUpdateWidget(covariant TokenChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_focused);
      widget.focusNode.addListener(_focused);
    }
    _panel?._refresh();
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_focused);
    _panel?._unregister(this);
    super.dispose();
  }

  void _insert(String name) {
    if (TokenChips.isComposing(controller)) return;
    _panel?._showContent?.call();
    final token = '{$name}';
    final value = controller.value;
    final append =
        (appendIfNoSelection || _panel != null) && !value.selection.isValid;
    final start = append
        ? value.text.length
        : value.selection.start.clamp(0, value.text.length);
    final end = append
        ? value.text.length
        : value.selection.end.clamp(0, value.text.length);
    final next = value.text.replaceRange(start, end, token);
    final cursor = start + token.length;
    controller.value = value.copyWith(
      text: next,
      selection: TextSelection.collapsed(offset: cursor),
      composing: TextRange.empty,
    );
    onInserted();
    if (_panel?._showContent != null) {
      final focus = focusNode;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focus.requestFocus();
      });
    } else {
      focusNode.requestFocus();
    }
  }

  Widget _chip(String name, {bool enabled = true}) {
    final tips = tokenHelpByName(l10n);
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tips[name] ?? '{$name}',
      child: ActionChip(
        key: Key('token-chip:$name'),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        label: SizedBox(
          width: double.infinity,
          child: Text(
            '{$name}',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppTheme.badgeSize,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        onPressed: enabled ? () => _insert(name) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_panel != null) return const SizedBox.shrink();
    return _TokenGrid(target: this);
  }
}

class _TokenGrid extends StatelessWidget {
  const _TokenGrid({required this.target});

  final _TokenChipsState? target;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var row = 0; row < titleTemplateTokens.length; row += 3) ...[
            if (row > 0) const SizedBox(height: 4),
            SizedBox(
              height: 30,
              child: Row(
                children: [
                  for (var col = 0; col < 3; col++) ...[
                    if (col > 0) const SizedBox(width: 4),
                    Expanded(
                      child: target == null
                          ? const SizedBox.shrink()
                          : target!._chip(titleTemplateTokens[row + col]),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SharedTokenScope extends InheritedWidget {
  const _SharedTokenScope({required this.panel, required super.child});

  final _SharedTokenPanelState panel;

  @override
  bool updateShouldNotify(_SharedTokenScope oldWidget) =>
      !identical(panel, oldWidget.panel);
}

/// 右ペイン上部に固定する、テキスト入力欄共通の差し込み欄。
class SharedTokenPanel extends StatefulWidget {
  const SharedTokenPanel({
    super.key,
    required this.child,
    required this.padding,
    this.selection,
  });

  final Widget child;
  final EdgeInsets padding;
  final Object? selection;

  static void bindContent(BuildContext context, VoidCallback callback) {
    final panel = context
        .getInheritedWidgetOfExactType<_SharedTokenScope>()
        ?.panel;
    panel?._showContent = callback;
  }

  @override
  State<SharedTokenPanel> createState() => _SharedTokenPanelState();
}

class _SharedTokenPanelState extends State<SharedTokenPanel> {
  VoidCallback? _showContent;
  final List<_TokenChipsState> _targets = [];
  _TokenChipsState? _active;
  bool _scheduled = false;

  _TokenChipsState? get _current {
    if (_active != null && _targets.contains(_active)) return _active;
    for (final target in _targets) {
      if (!target.widget.secondary) return target;
    }
    return _targets.isEmpty ? null : _targets.first;
  }

  void _register(_TokenChipsState target) {
    if (!_targets.contains(target)) _targets.add(target);
    if (target.focusNode.hasFocus) _active = target;
    _refresh();
  }

  void _unregister(_TokenChipsState target) {
    _targets.remove(target);
    if (identical(_active, target)) _active = null;
    _refresh();
  }

  void _activate(_TokenChipsState target) {
    if (identical(_active, target)) return;
    _active = target;
    _refresh();
  }

  void _refresh() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) setState(() {});
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @override
  void didUpdateWidget(covariant SharedTokenPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection) {
      _active = null;
      for (final target in _targets) {
        if (target.focusNode.hasFocus) {
          _active = target;
          break;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final japanese = Localizations.localeOf(context).languageCode == 'ja';
    final target = _current;
    final extras = target == null
        ? const <String>[]
        : target.tokens
              .where((name) => !titleTemplateTokens.contains(name))
              .toList();
    final label = target == null
        ? (japanese ? '差し込み' : 'Insert')
        : (japanese
              ? '差し込み先：${target.widget.label}'
              : 'Insert into: ${target.widget.label}');

    final title = Text(
      label,
      key: const Key('shared-token-target'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );

    return Card(
      child: _SharedTokenScope(
        panel: this,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const Key('shared-token-toolbar'),
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: scheme.outlineVariant),
                ),
              ),
              child: ExcludeFocus(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 28,
                      child: Row(
                        children: [
                          Expanded(
                            child: _targets.length > 1
                                ? PopupMenuButton<_TokenChipsState>(
                                    tooltip: japanese
                                        ? '差し込み先を選ぶ'
                                        : 'Choose insertion field',
                                    padding: EdgeInsets.zero,
                                    onSelected: (value) {
                                      if (!_targets.contains(value)) return;
                                      _activate(value);
                                      _showContent?.call();
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                            if (_targets.contains(value)) {
                                              value.focusNode.requestFocus();
                                            }
                                          });
                                    },
                                    itemBuilder: (_) => [
                                      for (final item in _targets)
                                        PopupMenuItem(
                                          value: item,
                                          child: Text(item.widget.label),
                                        ),
                                    ],
                                    child: Row(
                                      children: [
                                        Flexible(child: title),
                                        const Icon(
                                          Icons.arrow_drop_down,
                                          size: 18,
                                        ),
                                      ],
                                    ),
                                  )
                                : Align(
                                    alignment: Alignment.centerLeft,
                                    child: title,
                                  ),
                          ),
                          for (final name in extras)
                            SizedBox(
                              width: 58,
                              height: 28,
                              child: Tooltip(
                                message:
                                    tokenHelpByName(l10n)[name] ?? '{$name}',
                                child: ActionChip(
                                  key: Key('token-chip:$name'),
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: EdgeInsets.zero,
                                  labelPadding: EdgeInsets.zero,
                                  label: Text(
                                    '{$name}',
                                    style: TextStyle(
                                      fontSize: AppTheme.badgeSize,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  onPressed: () => target?._insert(name),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    _TokenGrid(target: target),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(padding: widget.padding, child: widget.child),
            ),
          ],
        ),
      ),
    );
  }
}

/// `findingTokenHelp` の各行から記号ごとの説明を取り出す。
Map<String, String> tokenHelpByName(AppLocalizations l10n) {
  final map = <String, String>{};
  for (final line in findingTokenHelpText(l10n).split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final match = RegExp(r'^\{([^}]+)\}').firstMatch(trimmed);
    if (match != null) {
      map[match.group(1)!] = trimmed;
    }
  }
  return map;
}

const titleTemplateTokens = ['page', 'index', 'n', 'group', 'task', 'comment'];

const captionTemplateTokens = ['page', 'index', 'n', 'comment', 'file'];
