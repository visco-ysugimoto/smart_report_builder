import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/widgets/notice_bar.dart';

Widget _app(Widget child) {
  return MaterialApp(
    locale: const Locale('ja'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('shows a spinner while work is in progress', (tester) async {
    await tester.pumpWidget(
      _app(
        const NoticeBar(
            status: 'PPTX を書き出しています',
            error: null,
            busy: true,
          ),
      ),
    );

    expect(find.byKey(const Key('notice-bar')), findsOneWidget);
    expect(find.byKey(const Key('notice-status')), findsOneWidget);
    expect(find.text('PPTX を書き出しています'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('shows an error icon when the message is an error', (tester) async {
    await tester.pumpWidget(
      _app(
        const NoticeBar(
          status: null,
          error: '書き出せませんでした',
          busy: false,
        ),
      ),
    );

    expect(find.byKey(const Key('notice-error')), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('message row sits above the content and keeps its height', (tester) async {
    await tester.pumpWidget(
      _app(
        const NoticeOverlay(
          status: 'プロジェクトを作成しました',
          error: null,
          busy: false,
          child: Text('枠の設定', key: Key('frame-settings')),
        ),
      ),
    );

    final notice = tester.getRect(find.byKey(const Key('notice-slot')));
    final frames = tester.getRect(find.byKey(const Key('frame-settings')));
    expect(notice.height, NoticeOverlay.rowHeight);
    expect(notice.bottom, lessThanOrEqualTo(frames.top));
    expect(find.text('プロジェクトを作成しました'), findsOneWidget);
  });
}
