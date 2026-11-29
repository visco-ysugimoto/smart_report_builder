import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/widgets/cover_form_dialog.dart';

void main() {
  const requestText = '''
案件No（Deal #）：84316
・正式案件名（Proper Project Name）：端子高さ検査
・正式取引先名（Proper Account Name）：北辰テクノロジー株式会社
・正式取引担当者名（Proper Contact Name）：森田様
アイテム名(Item Name)  ：基板用コネクタ
ワークサイズ(Work Size)：125 × 45 × 18 mm
検査内容(Inspection contents)：02:寸法検査
''';

  testWidgets('prefills the cover and returns the edited opinion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final request = parseEvaluationRequest(requestText)!;
    CoverFormValues? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showCoverFormDialog(
                context,
                request: request,
                reportName: request.reportNameFor(DateTime(2026, 11, 25)),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('表紙と評価結果'), findsWidgets);
    expect(find.text('北辰テクノロジー株式会社'), findsOneWidget);
    expect(find.text('森田様'), findsOneWidget);
    expect(find.text('基板用コネクタ'), findsOneWidget);
    expect(find.text('02:寸法検査'), findsOneWidget);

    final opinion = tester.widget<TextField>(
      find.byKey(const Key('cover-opinion')),
    );
    expect(opinion.maxLines, greaterThan(1));
    await tester.ensureVisible(find.byKey(const Key('cover-opinion')));
    await tester.enterText(
      find.byKey(const Key('cover-opinion')),
      '1行目\n2行目',
    );
    await tester.ensureVisible(find.byKey(const Key('cover-write')));
    await tester.tap(find.byKey(const Key('cover-write')));
    await tester.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.account, '北辰テクノロジー株式会社');
    expect(result!.contact, '森田様');
    expect(result!.project, '端子高さ検査');
    expect(result!.edition, '1');
    expect(result!.productName, '基板用コネクタ');
    expect(result!.productSize, '125 × 45 × 18 mm');
    expect(result!.inspection, '02:寸法検査');
    expect(result!.result, isEmpty);
    expect(result!.opinion, '1行目\n2行目');
    expect(result!.createdOn, formatCoverDate(DateTime.now()));
  });

  testWidgets('keeps the dialog open until the cover names are filled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final request = parseEvaluationRequest(requestText)!;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCoverFormDialog(
              context,
              request: request,
              reportName: '084316_261125_T01_会社_担当様_案件_01',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('cover-account')), '  ');
    await tester.ensureVisible(find.byKey(const Key('cover-write')));
    await tester.tap(find.byKey(const Key('cover-write')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('cover-error')), findsOneWidget);
    expect(find.byKey(const Key('cover-write')), findsOneWidget);
  });
}
