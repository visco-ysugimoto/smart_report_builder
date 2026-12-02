import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/app_settings.dart';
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
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/busy_overlay.dart';
import 'package:smart_report_preview/widgets/step_header.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppLocale.instance.load();
  await AppSettings.instance.load();
  runApp(const PreviewApp());
}

class PreviewApp extends StatefulWidget {
  const PreviewApp({super.key});

  @override
  State<PreviewApp> createState() => _PreviewAppState();
}

class _PreviewAppState extends State<PreviewApp> {
  late final AppState _state = AppState();
  late final ReportService _service = ReportService(_state);

  @override
  void initState() {
    super.initState();
    AppLocale.instance.addListener(_onLocale);
  }

  @override
  void dispose() {
    AppLocale.instance.removeListener(_onLocale);
    super.dispose();
  }

  void _onLocale() {
    _state.clearMessages();
    setState(() {});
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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () {
          if (state.hasOpenProject && !state.busy) service.save();
        },
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () {
          service.undo();
        },
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () {
          service.redo();
        },
      },
      child: Focus(
        autofocus: true,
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
                    children: const [
                      StartScreen(),
                      DocumentsScreen(),
                      CameraStepScreen(),
                      MasterSlideScreen(),
                      ExpandScreen(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
