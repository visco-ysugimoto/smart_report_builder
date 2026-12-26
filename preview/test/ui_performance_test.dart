import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/busy_overlay.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
import 'package:smart_report_preview/widgets/slide_project.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';
import 'package:smart_report_preview/widgets/thumbnail_strip.dart';

String project(String title) => jsonEncode({
  'slides': [
    {
      'id': 's1',
      'name': 'スライド1',
      'slide': {'title': title, 'bindings': []},
    },
    {
      'id': 's2',
      'name': 'スライド2',
      'slide': {'title': '二枚目', 'bindings': []},
    },
  ],
  'assets': [],
});

AppState openState([String name = 'a']) {
  final state = AppState();
  state.setProject(
    directory: 'C:\\$name',
    projectPath: 'C:\\$name\\project.json',
    layoutPath: 'C:\\$name\\layout.json',
    pptxPath: 'C:\\$name\\report.pptx',
  );
  state.updateDocuments(
    layout: const LayoutResult(
      schemaVersion: 1,
      slideWidthPt: 400,
      slideHeightPt: 300,
      elements: [],
      violations: [],
      skippedElementIds: [],
      previewMode: 'content',
    ),
    projectJson: project('元のタイトル'),
  );
  state.selectSlide('s1');
  return state;
}

class TemplateService extends Fake implements ReportService {
  TemplateService(this.state);
  final AppState state;
  final calls = <String>[];
  bool fail = false;
  double thumbWidth = 960;

  @override
  Future<void> setTemplates({
    String? title,
    String? caption,
    bool propagateError = false,
  }) async {
    if (fail) throw StateError('保存できません');
    calls.add('${state.projectPath}|$title|$caption');
    state.setTemplates(title: title, caption: caption);
  }

  @override
  Future<List<Map<String, dynamic>>?> loadThumbnails() async => [
    for (final id in ['s1', 's2'])
      {
        'slideId': id,
        'slideWidthPt': thumbWidth,
        'slideHeightPt': 540,
        'elements': [],
      },
  ];
}

Widget host(AppState state, ReportService service, Widget child) => AppScope(
  state: state,
  service: service,
  child: MaterialApp(
    locale: const Locale('ja'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SizedBox(width: 400, height: 700, child: child)),
  ),
);

void main() {
  test('decoded project follows edits, undo and invalid input', () {
    final first = project('最初');
    final second = project('変更後');
    expect(
      identical(decodeProjectJson(first), decodeProjectJson(first)),
      isTrue,
    );
    expect(slideProjectValues(first, 's1')!.title, '最初');
    expect(slideProjectValues(second, 's1')!.title, '変更後');
    expect(
      slideProjectValues(String.fromCharCodes(first.codeUnits), 's1')!.title,
      '最初',
    );
    expect(slideProjectValues('{broken', 's1'), isNull);
    expect(slideProjectValues(second, 's1')!.title, '変更後');
  });

  testWidgets('template input is pending immediately and flushed once', (
    tester,
  ) async {
    final state = openState();
    final service = TemplateService(state);
    await tester.pumpWidget(host(state, service, const FindingEditor()));
    await tester.enterText(
      find.byKey(const Key('finding-title')),
      '新しい {page}',
    );
    expect(state.hasPendingSlideEdit, isTrue);
    expect(service.calls, isEmpty);

    var slideCommits = 0;
    state.pendingSlideEdit = () async {
      slideCommits++;
      state.pendingSlideEdit = null;
    };
    await state.flushSlideEdit();
    expect(service.calls, ['C:\\a\\project.json|新しい {page}|']);
    expect(slideCommits, 1);
    expect(state.hasPendingSlideEdit, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(service.calls.length, 1);
  });

  testWidgets(
    'template input survives leaving the field and disposing editor',
    (tester) async {
      final state = openState();
      final service = TemplateService(state);
      await tester.pumpWidget(host(state, service, const FindingEditor()));
      await tester.enterText(find.byKey(const Key('finding-caption')), '説明');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(service.calls, ['C:\\a\\project.json||説明']);

      await tester.enterText(find.byKey(const Key('finding-caption')), '閉じる直前');
      await tester.pumpWidget(host(state, service, const SizedBox()));
      await tester.pump();
      expect(service.calls.last, 'C:\\a\\project.json||閉じる直前');
      expect(service.calls.length, 2);
    },
  );

  testWidgets('failed template edit remains pending and can be retried', (
    tester,
  ) async {
    final state = openState();
    final service = TemplateService(state)..fail = true;
    await tester.pumpWidget(host(state, service, const FindingEditor()));
    await tester.enterText(find.byKey(const Key('finding-title')), '再試行');
    await expectLater(state.flushSlideEdit(), throwsStateError);
    expect(state.hasPendingSlideEdit, isTrue);
    service.fail = false;
    await state.flushSlideEdit();
    expect(service.calls, ['C:\\a\\project.json|再試行|']);
    expect(state.hasPendingSlideEdit, isFalse);
  });

  testWidgets('discarded template input is not applied to another project', (
    tester,
  ) async {
    final state = openState();
    final service = TemplateService(state);
    await tester.pumpWidget(host(state, service, const FindingEditor()));
    await tester.enterText(find.byKey(const Key('finding-title')), '破棄');
    state.closeProject();
    await tester.pump(const Duration(seconds: 2));
    expect(service.calls, isEmpty);

    final other = openState('a');
    final otherService = TemplateService(other);
    await tester.pumpWidget(host(other, otherService, const FindingEditor()));
    await tester.enterText(find.byKey(const Key('finding-title')), '別案件');
    other.setProject(
      directory: r'C:\b',
      projectPath: r'C:\b\project.json',
      layoutPath: r'C:\b\layout.json',
      pptxPath: r'C:\b\report.pptx',
    );
    await other.flushSlideEdit();
    expect(otherService.calls, isEmpty);
  });

  testWidgets(
    'timeline updates titles and clears thumbnails between projects',
    (tester) async {
      final state = openState();
      final service = TemplateService(state);
      await tester.pumpWidget(host(state, service, const ThumbnailStrip()));
      await tester.pump();
      expect(find.text('元のタイトル'), findsOneWidget);
      expect(find.byKey(const Key('timeline-thumb:s1')), findsOneWidget);

      state.updateDocuments(projectJson: project('変更したタイトル'));
      await tester.pump();
      await tester.pump();
      expect(find.text('変更したタイトル'), findsOneWidget);
      expect(find.text('元のタイトル'), findsNothing);

      state.updateDocuments(projectJson: project('元のタイトル'));
      await tester.pump();
      await tester.pump();
      expect(find.text('元のタイトル'), findsOneWidget);

      state.closeProject();
      await tester.pump();
      expect(find.byKey(const Key('timeline-thumb:s1')), findsNothing);
      expect(find.text('元のタイトル'), findsNothing);
    },
  );

  testWidgets('image search explains no results and restores the list', (
    tester,
  ) async {
    final state = AppState();
    state.addLibrarySource(
      const LibrarySource(
        id: 'src-1',
        kind: LibrarySourceKind.files,
        label: 'files',
        origin: r'C:\img',
        groups: [
          LibraryGroup(
            id: 'g',
            label: '全体',
            images: [
              LibraryImage(
                id: 'img-1',
                name: 'photo.png',
                sourceId: 'src-1',
                filePath: r'C:\img\photo.png',
              ),
            ],
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      host(state, TemplateService(state), const SourceTray(scope: 'master')),
    );
    await tester.enterText(find.byKey(const Key('master-search')), '存在しない');
    await tester.pump();
    expect(find.byKey(const Key('master-no-search-results')), findsOneWidget);
    await tester.tap(find.byKey(const Key('master-reset-search')));
    await tester.pump();
    expect(find.byKey(const Key('master-no-search-results')), findsNothing);
    expect(find.byKey(const Key('master:img-1')), findsOneWidget);
  });

  testWidgets('short busy periods block input without flashing the overlay', (
    tester,
  ) async {
    var taps = 0;
    Widget build(bool busy) => MaterialApp(
      locale: const Locale('ja'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: BusyOverlay(
        busy: busy,
        message: '処理中',
        child: Center(
          child: TextButton(onPressed: () => taps++, child: const Text('操作')),
        ),
      ),
    );
    await tester.pumpWidget(build(true));
    await tester.tap(find.text('操作'), warnIfMissed: false);
    expect(taps, 0);
    expect(find.text('処理中'), findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(build(false));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('処理中'), findsNothing);
    await tester.tap(find.text('操作'));
    expect(taps, 1);

    await tester.pumpWidget(build(true));
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.text('処理中'), findsOneWidget);
    await tester.pumpWidget(build(false));
  });
}
