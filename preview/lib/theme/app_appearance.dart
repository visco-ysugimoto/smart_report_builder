import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/app_settings.dart'
    show smartReportStorageRoot;

/// 操作画面の明るさ。レポートの色設定とは別に保存する。
enum AppAppearanceMode { system, light, dark }

AppAppearanceMode parseAppearanceMode(String? raw) {
  switch ((raw ?? '').trim()) {
    case 'system':
      return AppAppearanceMode.system;
    case 'dark':
      return AppAppearanceMode.dark;
    default:
      return AppAppearanceMode.light;
  }
}

String appearanceModeName(AppAppearanceMode mode) {
  return switch (mode) {
    AppAppearanceMode.system => 'system',
    AppAppearanceMode.light => 'light',
    AppAppearanceMode.dark => 'dark',
  };
}

ThemeMode themeModeOf(AppAppearanceMode mode) {
  return switch (mode) {
    AppAppearanceMode.system => ThemeMode.system,
    AppAppearanceMode.light => ThemeMode.light,
    AppAppearanceMode.dark => ThemeMode.dark,
  };
}

/// タイトルバーを暗くするか。system のときは OS の明るさに合わせる。
bool titleBarDark(AppAppearanceMode mode, Brightness platform) {
  return switch (mode) {
    AppAppearanceMode.dark => true,
    AppAppearanceMode.light => false,
    AppAppearanceMode.system => platform == Brightness.dark,
  };
}

/// 選んだ画面の明るさをユーザーごとに保存する。
class AppAppearance extends ChangeNotifier {
  AppAppearance({File? file}) : _fileOverride = file;

  static final AppAppearance instance = AppAppearance();

  final File? _fileOverride;
  AppAppearanceMode _mode = AppAppearanceMode.light;

  AppAppearanceMode get mode => _mode;

  ThemeMode get themeMode => themeModeOf(_mode);

  Future<void> load() async {
    try {
      final file = _storage;
      if (!await file.exists()) return;
      _mode = parseAppearanceMode(await file.readAsString());
      notifyListeners();
    } on IOException {
      return;
    }
  }

  Future<void> use(AppAppearanceMode mode) async {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
    try {
      final file = _storage;
      await file.parent.create(recursive: true);
      await file.writeAsString(appearanceModeName(mode));
    } on IOException {
      // 保存できなくても、この起動中の表示は切り替わったままにする。
    }
  }

  File get storageFile => _storage;

  File get _storage {
    final override = _fileOverride;
    if (override != null) return override;
    return File(
      '${smartReportStorageRoot()}${Platform.pathSeparator}appearance.txt',
    );
  }
}
