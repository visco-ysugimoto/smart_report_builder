import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/widgets/busy_overlay.dart';

void main() {
  testWidgets('shows slow hint after 30 seconds busy', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const BusyOverlay(
          busy: true,
          message: 'Working',
          child: SizedBox(),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('経過'), findsNothing);
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.textContaining('経過'), findsOneWidget);
    for (var second = 0; second < 31; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining('数分かかる'), findsOneWidget);
  });
}