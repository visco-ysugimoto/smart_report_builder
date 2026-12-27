import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

/// 再利用したウィジェットから、最新の操作処理を呼び出すための参照。
class Latest<T> {
  Latest(this.value);
  T value;
}

/// 表示内容が同じ間は、以前に作ったウィジェットを再利用する。
class RebuildCache<T> extends StatefulWidget {
  const RebuildCache({
    super.key,
    required this.dependencies,
    required this.builder,
    required this.value,
  });

  final List<Object?> dependencies;
  final T value;
  final Widget Function(BuildContext context, Latest<T> latest) builder;

  @override
  State<RebuildCache<T>> createState() => _RebuildCacheState<T>();
}

class _RebuildCacheState<T> extends State<RebuildCache<T>> {
  Widget? _child;
  Locale? _locale;
  ThemeData? _theme;
  late final Latest<T> _latest = Latest<T>(widget.value);

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final theme = Theme.of(context);
    _latest.value = widget.value;
    if (_child == null || locale != _locale || theme != _theme) {
      _locale = locale;
      _theme = theme;
      _child = widget.builder(context, _latest);
    }
    return _child!;
  }

  @override
  void didUpdateWidget(covariant RebuildCache<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _latest.value = widget.value;
    if (!listEquals(oldWidget.dependencies, widget.dependencies)) {
      _child = null;
    }
  }
}
