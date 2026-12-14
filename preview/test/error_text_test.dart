import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/state/error_text.dart';

void main() {
  const generic = '汎用エラー';

  test('strips FormatException prefix', () {
    final result = humanizeError(
      FormatException('項目が足りません'),
      generic: generic,
    );
    expect(result.headline, '項目が足りません');
    expect(result.detail, isNull);
  });

  test('strips Exception prefix from string errors', () {
    final result = humanizeError(
      Exception('保存に失敗'),
      generic: generic,
    );
    expect(result.headline, '保存に失敗');
  });

  test('uses last traceback line as headline with full detail', () {
    const raw = '''
Traceback (most recent call last):
  File "tool.py", line 1, in <module>
    raise RuntimeError('boom')
RuntimeError: boom''';
    final result = humanizeError(raw, generic: generic);
    expect(result.headline, 'RuntimeError: boom');
    expect(result.detail, raw.trim());
  });

  test('splits multiline text into headline and detail', () {
    const raw = '見出し行\n2行目\n3行目';
    final result = humanizeError(raw, generic: generic);
    expect(result.headline, '見出し行');
    expect(result.detail, raw);
  });

  test('empty error uses generic headline', () {
    final result = humanizeError('', generic: generic);
    expect(result.headline, generic);
    expect(result.detail, isNull);

    final nullResult = humanizeError(null, generic: generic);
    expect(nullResult.headline, generic);
  });
}