import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/widgets/notice_bar.dart';

void main() {
  testWidgets('shows a spinner while work is in progress', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NoticeBar(
            status: 'PPTX を書き出しています',
            error: null,
            busy: true,
          ),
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
      const MaterialApp(
        home: Scaffold(
          body: NoticeBar(
            status: null,
            error: '書き出せませんでした',
            busy: false,
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('notice-error')), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
