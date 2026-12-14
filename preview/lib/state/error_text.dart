/// 画面向けに整形したエラー文言。
class HumanError {
  const HumanError({required this.headline, this.detail});

  final String headline;
  final String? detail;
}

/// 例外・文字列から接頭辞や Traceback を除き、短い見出しと詳細に分ける。
HumanError humanizeError(
  Object? error, {
  String generic = '処理に失敗しました。詳細を確認してください',
}) {
  if (error == null) return HumanError(headline: generic);

  String raw;
  if (error is FormatException) {
    raw = error.message.trim();
  } else {
    raw = error.toString().trim();
  }

  for (final prefix in const [
    'FormatException: ',
    'Exception: ',
    'Bad state: ',
    'StateError: ',
  ]) {
    if (raw.startsWith(prefix)) {
      raw = raw.substring(prefix.length).trim();
      break;
    }
  }

  if (raw.isEmpty) return HumanError(headline: generic);

  if (raw.contains('Traceback (most recent call last)')) {
    final lines = raw
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final headline = lines.isEmpty ? generic : lines.last;
    return HumanError(headline: headline, detail: raw);
  }

  if (raw.contains('\n') || raw.contains('\r')) {
    final first = raw.split(RegExp(r'\r?\n')).first.trim();
    return HumanError(
      headline: first.isEmpty ? generic : first,
      detail: raw,
    );
  }

  return HumanError(headline: raw);
}
