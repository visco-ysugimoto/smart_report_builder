import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/right_pane_tabs.dart';
import 'package:smart_report_preview/widgets/slide_project.dart';

final _caches = Expando<_FitCache>();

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

bool _sameContent(String? a, String? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  try {
    final x = decodeProjectJson(a);
    final y = decodeProjectJson(b);
    if (x is! Map || y is! Map) return false;
    final keys = {...x.keys, ...y.keys}..remove('activeSlideId');
    for (final key in keys) {
      if (x.containsKey(key) != y.containsKey(key) ||
          !_sameJson(x[key], y[key])) {
        return false;
      }
    }
    return true;
  } on FormatException {
    return false;
  }
}

/// 結果レイアウトと展開画面で、全ページの確認結果を共有する。
class _FitCache extends ChangeNotifier {
  String? path;
  String? json;
  bool checked = false;
  List<Map> issues = const [];
  int pages = 0;
  Object? error;
  Future<void>? running;
  int revision = 0;

  bool matches(AppState state) {
    if (!checked || path != state.projectPath) return false;
    if (json == state.projectJson) return true;
    if (_sameContent(json, state.projectJson)) {
      json = state.projectJson;
      return true;
    }
    return false;
  }

  void syncProject(AppState state) {
    if (path != state.projectPath) {
      path = state.projectPath;
      json = null;
      checked = false;
      issues = const [];
      pages = 0;
      error = null;
      revision++;
    }
  }

  Future<void> check(AppState state, ReportService service) {
    final active = running;
    if (active != null) return active;
    final future = _run(state, service);
    running = future;
    return future.whenComplete(() {
      running = null;
      notifyListeners();
    });
  }

  Future<void> _run(AppState state, ReportService service) async {
    if (!state.hasOpenProject) return;
    syncProject(state);
    final requestedPath = state.projectPath;
    final requestedJson = state.projectJson;
    final requestedRevision = revision;
    try {
      final data = await service.checkPageFit();
      if (state.projectPath != requestedPath || revision != requestedRevision) {
        return;
      }
      issues = [
        for (final issue in (data['issues'] as List? ?? const []))
          if (issue is Map) Map<String, dynamic>.from(issue),
      ];
      pages = (data['pages'] as num?)?.toInt() ?? 0;
      error = null;
    } catch (e) {
      if (state.projectPath != requestedPath || revision != requestedRevision) {
        return;
      }
      error = e;
    }
    path = requestedPath;
    json = requestedJson;
    checked = true;
  }
}

/// キャンバス左上に、現在のページの不足と全ページの収まり警告をまとめて表示する。
class FitWarningBadge extends StatefulWidget {
  const FitWarningBadge({
    super.key,
    required this.result,
    required this.master,
    required this.color,
    this.onSelect,
  });

  final LayoutResult result;
  final bool master;
  final Color color;
  final ValueChanged<String?>? onSelect;

  @override
  State<FitWarningBadge> createState() => _FitWarningBadgeState();
}

class _FitWarningBadgeState extends State<FitWarningBadge> {
  late AppState _state;
  late ReportService _service;
  _FitCache? _cache;
  Timer? _timer;
  bool _visible = true;
  bool _wasVisible = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = AppScope.stateOf(context);
    _service = AppScope.serviceOf(context);
    final cache = _caches[_service] ??= _FitCache();
    if (!identical(cache, _cache)) {
      _cache?.removeListener(_changed);
      _cache = cache;
      cache.addListener(_changed);
    }
    _visible = TickerMode.valuesOf(context).enabled;
    cache.syncProject(_state);
    _schedule();
    _wasVisible = _visible;
  }

  @override
  void didUpdateWidget(covariant FitWarningBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _schedule();
  }

  void _schedule({bool force = false}) {
    final cache = _cache;
    if (cache == null) return;
    if (!_visible || !_state.hasOpenProject) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (!force && cache.matches(_state)) {
      // 展開画面を開いたときは、キャッシュが同じ内容なら再計算せず表示する。
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (cache.running != null) return;
    if (_timer != null && !force && _lastScheduled == _state.projectJson) {
      return;
    }
    _timer?.cancel();
    _lastScheduled = _state.projectJson;
    final entering = !_wasVisible && _visible;
    _timer = Timer(
      Duration(milliseconds: entering || !cache.checked ? 250 : 450),
      () {
        _timer = null;
        if (!mounted || !_visible || !_state.hasOpenProject) return;
        if (_state.busy) {
          _lastScheduled = null;
          _schedule();
          return;
        }
        if (!force && cache.matches(_state)) return;
        unawaited(cache.check(_state, _service));
      },
    );
  }

  String? _lastScheduled;

  @override
  void dispose() {
    _timer?.cancel();
    _cache?.removeListener(_changed);
    super.dispose();
  }

  List<LayoutViolation> _localViolations(_FitCache cache) {
    final current = widget.master
        ? firstSlideIdInProject(_state.projectJson)
        : _state.selectedSlideId ?? firstSlideIdInProject(_state.projectJson);
    return [
      for (final violation in widget.result.violations)
        if (!(violation.code == 'text_overflow' &&
            cache.issues.any(
              (issue) =>
                  '${issue['slideId']}' == current &&
                  '${issue['elementId']}' == violation.elementId &&
                  (issue['messages'] as List? ?? const []).any(
                    (message) => '$message'.startsWith('文章が枠に収まりません'),
                  ),
            )))
          violation,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cache = _cache!;
    final local = _localViolations(cache);
    final count =
        local.length + cache.issues.length + (cache.error == null ? 0 : 1);
    if (count == 0) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final label = cache.issues.isEmpty && cache.error == null
        ? l10n.issueCount(count)
        : '注意 $count 件';
    return Semantics(
      label: label,
      button: true,
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const Key('canvas-violations'),
          borderRadius: BorderRadius.circular(999),
          onTap: _show,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: widget.color),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning_amber_outlined,
                  size: 14,
                  color: widget.color,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: AppTheme.badgeSize,
                    color: widget.color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _show() async {
    final cache = _cache!;
    final state = _state;
    final service = _service;
    final project = state.projectPath;
    if (cache.error != null || !cache.matches(state)) {
      _schedule(force: true);
    }
    Object? selected;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => ListenableBuilder(
        listenable: Listenable.merge([cache, state]),
        builder: (context, _) {
          final l10n = AppLocalizations.of(context);
          final local = _localViolations(cache);
          final issues = cache.issues;
          final count =
              local.length + issues.length + (cache.error == null ? 0 : 1);
          final pages = {for (final issue in issues) issue['slideId']};
          return AlertDialog(
            key: const Key('format-check-dialog'),
            title: Text('注意 $count 件'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in local)
                      ListTile(
                        key: Key(
                          'canvas-violation:${item.code}:${item.elementId}',
                        ),
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.error_outline, color: widget.color),
                        title: Text(
                          describeViolation(item, widget.result.elements, l10n),
                        ),
                        onTap: () {
                          selected = item;
                          Navigator.of(dialogContext).pop();
                        },
                      ),
                    if (local.isNotEmpty && issues.isNotEmpty) const Divider(),
                    if (issues.isNotEmpty) ...[
                      Text(
                        '全${cache.pages}ページ中、${pages.length}ページに確認が必要な箇所があります。'
                        '文字の縮小や文章の省略は行っていません。',
                      ),
                      const SizedBox(height: 8),
                      for (var index = 0; index < issues.length; index++)
                        ListTile(
                          key: Key('format-issue:$index'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          title: Text(
                            '${issues[index]['page']}ページ　${issues[index]['name']}'
                            '${issues[index]['individual'] == true ? '（個別修正あり）' : ''}',
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final message
                                  in (issues[index]['messages'] as List? ??
                                      const []))
                                Text('$message'),
                              const SizedBox(height: 2),
                              Text(
                                '${issues[index]['text']}',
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
                          trailing: MediaQuery.sizeOf(context).width < 700
                              ? const Icon(Icons.chevron_right)
                              : const Text('このページを調整'),
                          onTap: () {
                            selected = issues[index];
                            Navigator.of(dialogContext).pop();
                          },
                        ),
                    ],
                    if (cache.running != null)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('収まりを確認しています…'),
                      ),
                    if (cache.error != null) ...[
                      Text(
                        '収まりを確認できませんでした：${cache.error}',
                        style: TextStyle(color: widget.color),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: () {
                            if (state.hasOpenProject) {
                              unawaited(cache.check(state, service));
                            }
                          },
                          child: const Text('再確認'),
                        ),
                      ),
                    ],
                    if (count == 0 && cache.running == null)
                      const Text('確認が必要な箇所はありません。'),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(l10n.close),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || state.projectPath != project) return;
    final choice = selected;
    if (choice is LayoutViolation) {
      widget.onSelect?.call(choice.elementId);
    } else if (choice is Map) {
      try {
        await RightPaneTabs.openFitIssue(state, choice, master: widget.master);
      } catch (error) {
        state.setError(error.toString());
      }
    }
  }
}
