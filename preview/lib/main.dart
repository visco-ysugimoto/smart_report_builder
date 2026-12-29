import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:smart_report_preview/app_shortcuts.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/screens/camera_step_screen.dart';
import 'package:smart_report_preview/screens/documents_screen.dart';
import 'package:smart_report_preview/screens/expand_screen.dart';
import 'package:smart_report_preview/screens/master_slide_screen.dart';
import 'package:smart_report_preview/screens/start_screen.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/svg_list_update.dart';
import 'package:smart_report_preview/theme/app_appearance.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/theme/window_theme.dart';
import 'package:smart_report_preview/widgets/busy_overlay.dart';
import 'package:smart_report_preview/widgets/step_header.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLocale.instance.load();
  await AppSettings.instance.load();
  await AppAppearance.instance.load();
  // 上書き途中停止の previous を起動時に復旧／掃除する。
  final caseRoot = AppSettings.instance.defaults.caseRootOrDefault.trim();
  if (caseRoot.isNotEmpty) {
    await cleanupOrphanCaseStaging(Directory(caseRoot));
  }
  // 保存先が空のときだけ同梱キャッシュをシード（失敗しても起動は続行）。
  try {
    await seedBundledSvgCacheIfEmpty();
  } catch (_) {}
  runApp(const PreviewApp());
}

class PreviewApp extends StatefulWidget {
  const PreviewApp({super.key});

  @override
  State<PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<PreviewApp> with WidgetsBindingObserver {
  late final AppState _state = AppState();
  late final ReportService _service = ReportService(_state);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLocale.instance.addListener(_onLocale);
    AppAppearance.instance.addListener(_onAppearance);
    _syncTitleBar();
    // SharePoint 差分はバックグラウンド。失敗時は印を出さず起動を妨げない。
    Future<void>(() async {
      final diff = await checkSvgListUpdates(allowLoginPrompt: false);
      if (!mounted) return;
      if (diff != null && diff.hasUpdates) {
        _state.setSvgListHasUpdates(true);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppLocale.instance.removeListener(_onLocale);
    AppAppearance.instance.removeListener(_onAppearance);
    super.dispose();
  }

  void _onLocale() {
    _state.clearMessages();
    setState(() {});
  }

  void _onAppearance() {
    _syncTitleBar();
    setState(() {});
  }

  @override
  void didChangePlatformBrightness() {
    _syncTitleBar();
  }

  void _syncTitleBar() {
    final platform =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    WindowTheme.setDark(titleBarDark(AppAppearance.instance.mode, platform));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Smart Report Builder',
      debugShowCheckedModeBanner: false,
      locale: AppLocale.instance.locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: AppAppearance.instance.themeMode,
      home: AppScope(
        state: _state,
        service: _service,
        child: const _RootRouter(),
      ),
    );
  }
}

class _RootRouter extends StatefulWidget {
  const _RootRouter();

  @override
  State<_RootRouter> createState() => _RootRouterState();
}

class _RootRouterState extends State<_RootRouter> {
  late final AppLifecycleListener _lifecycle;
  final Set<int> _visited = {};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: () async =>
        await confirmUnsavedEdits(context) ? AppExitResponse.exit : AppExitResponse.cancel);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  static const _allScreens = <Widget>[
    StartScreen(),
    DocumentsScreen(),
    CameraStepScreen(),
    MasterSlideScreen(),
    ExpandScreen(),
  ];

  // 初めて開くまでは画面を作らず、開いた画面は入力内容を保つため残す。
  List<Widget> _screens(int current) {
    _visited.add(current);
    return [
      for (var i = 0; i < _allScreens.length; i++)
        if (_visited.contains(i))
          TickerMode(
            enabled: i == current,
            child: ExcludeFocus(
              excluding: i != current,
              child: _allScreens[i],
            ),
          )
        else
          const SizedBox.shrink(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    return AppShortcutScope(
      onSave: () {
        if (state.hasOpenProject && !state.busy) service.save();
      },
      onUndo: () => service.undo(),
      onRedo: () => service.redo(),
      child: Scaffold(
        body: BusyOverlay(
          busy: state.busy,
          message: state.statusMessage ??
              AppLocalizations.of(context).workingPleaseWait,
          child: Column(
            children: [
              const StepHeader(),
              Expanded(
                child: IndexedStack(
                  index: state.step.index,
                  sizing: StackFit.expand,
                  children: _screens(state.step.index),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
