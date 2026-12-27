import 'dart:convert';

final List<(String, dynamic)> _cache = [];

/// 表示用にプロジェクト JSON を読み取る。返した値は変更しないこと。
/// 文字列の内容をキーにするため、編集・元に戻す・案件切替で内容が変われば読み直す。
dynamic decodeProjectJson(String source) {
  for (var i = 0; i < _cache.length; i++) {
    final entry = _cache[i];
    if (identical(entry.$1, source) || entry.$1 == source) {
      if (i != 0) {
        _cache.removeAt(i);
        _cache.insert(0, entry);
      }
      return entry.$2;
    }
  }
  final decoded = jsonDecode(source);
  _cache.insert(0, (source, decoded));
  if (_cache.length > 2) _cache.removeLast();
  return decoded;
}
