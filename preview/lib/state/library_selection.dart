import 'package:flutter/foundation.dart';

/// 画像ソースで操作対象にしている画像。展開に使う指定やスライドへの配置とは別。
class LibrarySelection extends ChangeNotifier {
  Set<String> _ids = <String>{};
  String? anchor;

  Set<String> get ids => _ids;
  int get length => _ids.length;
  bool contains(String id) => _ids.contains(id);

  void set(Iterable<String> ids, {String? anchor}) {
    final next = Set<String>.of(ids);
    this.anchor = anchor;
    if (setEquals(next, _ids)) return;
    _ids = next;
    notifyListeners();
  }

  void clear() => set(const <String>[]);

  @override
  void dispose() {
    _ids = <String>{};
    super.dispose();
  }
}
