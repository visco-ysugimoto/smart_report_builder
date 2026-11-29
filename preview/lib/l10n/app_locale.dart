import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

/// 画面の表示言語。選んだ言語はユーザーごとに保存する。
class AppLocale extends ChangeNotifier {
  AppLocale._();

  static final AppLocale instance = AppLocale._();

  static const supported = [Locale('ja'), Locale('en')];

  Locale _locale = const Locale('ja');

  Locale get locale => _locale;

  static AppLocalizations get current =>
      lookupAppLocalizations(instance.locale);

  /// 保存が無いときは、OS が英語なら英語、それ以外は日本語にする。
  Future<void> load() async {
    final saved = await _read();
    final code = saved ?? PlatformDispatcher.instance.locale.languageCode;
    _locale = Locale(code == 'en' ? 'en' : 'ja');
    notifyListeners();
  }

  Future<void> use(String languageCode) async {
    if (languageCode != 'ja' && languageCode != 'en') return;
    if (_locale.languageCode == languageCode) return;
    _locale = Locale(languageCode);
    notifyListeners();
    await _write(languageCode);
  }

  File get _file {
    final base =
        Platform.environment['APPDATA'] ??
        Platform.environment['HOME'] ??
        Directory.systemTemp.path;
    return File(
      '$base${Platform.pathSeparator}SmartReportBuilder${Platform.pathSeparator}locale.txt',
    );
  }

  Future<String?> _read() async {
    try {
      final file = _file;
      if (!await file.exists()) return null;
      final code = (await file.readAsString()).trim();
      if (code == 'ja' || code == 'en') return code;
      return null;
    } on IOException {
      return null;
    }
  }

  Future<void> _write(String code) async {
    try {
      final file = _file;
      await file.parent.create(recursive: true);
      await file.writeAsString(code);
    } on IOException {
      // 保存できなくても、この起動中の表示は切り替わったままにする。
    }
  }
}
