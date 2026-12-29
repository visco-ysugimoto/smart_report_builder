import 'dart:io';

import 'package:flutter/services.dart';

/// Windows のタイトルバーを、アプリで選んだ明るさに合わせる。
class WindowTheme {
  static const _channel = MethodChannel('smart_report_builder/window_theme');

  static Future<void> setDark(bool dark) async {
    if (!Platform.isWindows) return;
    try {
      await _channel.invokeMethod<void>('setDark', dark);
    } on MissingPluginException {
      // テストや、まだ窓ができていないときは何もしない。
    } on PlatformException {
      // タイトルバーを変えられなくても、画面のテーマは切り替える。
    }
  }
}
