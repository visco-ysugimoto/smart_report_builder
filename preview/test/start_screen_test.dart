import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/screens/start_screen.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';

void main() {
  testWidgets('shows clipboard import before a case folder exists', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppScope(
          state: state,
          service: ReportService(state),
          child: const StartScreen(),
        ),
      ),
    );

    expect(find.byKey(const Key('start-read-clipboard')), findsOneWidget);
    expect(find.text('評価レポート 横'), findsOneWidget);
    expect(find.text('評価レポート 縦'), findsOneWidget);
    expect(find.byKey(const Key('start-choose-folder')), findsOneWidget);
    expect(find.byKey(const Key('start-create-folder')), findsNothing);
  });
}
