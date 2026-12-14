import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/widgets/notice_banner.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    locale: const Locale('ja'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('shows error styling', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const NoticeBanner(
          kind: NoticeKind.error,
          message: '失敗しました',
        ),
      ),
    );

    expect(find.text('失敗しました'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('info auto-dismiss calls onDismiss after 6 seconds', (tester) async {
    var dismissed = false;
    await tester.pumpWidget(
      _wrap(
        NoticeBanner(
          kind: NoticeKind.success,
          message: '完了',
          onDismiss: () => dismissed = true,
          autoDismiss: const Duration(seconds: 6),
        ),
      ),
    );

    expect(dismissed, isFalse);
    await tester.pump(const Duration(seconds: 6));
    expect(dismissed, isTrue);
  });

  testWidgets('dispose cancels pending auto-dismiss timer', (tester) async {
    var dismissed = false;
    await tester.pumpWidget(
      _wrap(
        NoticeBanner(
          kind: NoticeKind.info,
          message: '処理中',
          onDismiss: () => dismissed = true,
          autoDismiss: const Duration(seconds: 6),
        ),
      ),
    );

    await tester.pumpWidget(_wrap(const SizedBox.shrink()));
    await tester.pump(const Duration(seconds: 6));
    expect(dismissed, isFalse);
  });
}