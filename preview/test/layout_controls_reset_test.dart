import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/screens/expand_screen.dart';
import 'package:smart_report_preview/screens/master_slide_screen.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';

LayoutResult _layout({bool zoom = true, bool violation = false}) =>
    LayoutResult.fromJson({
      'schemaVersion': 1,
      'slideWidthPt': 720,
      'slideHeightPt': 540,
      'previewMode': 'content',
      'violations': [
        if (violation)
          {
            'code': 'unassigned_image',
            'elementId': 'frame-1',
            'message': '画像がありません',
          },
      ],
      'elements': [
        {
          'elementId': 'frame-1',
          'kind': 'image_frame',
          'roleId': 'image',
          'displayName': '全体画像',
          'frame': {'x': 20, 'y': 80, 'width': 300, 'height': 250},
          'contentRect': {'x': 20, 'y': 80, 'width': 300, 'height': 250},
          'text': '全体',
          'fitMode': 'contain',
        },
        {
          'elementId': 'frame-2',
          'kind': 'image_frame',
          'roleId': zoom ? 'zoom' : 'image',
          'displayName': '二枚目',
          'frame': {'x': 380, 'y': 80, 'width': 300, 'height': 250},
          'contentRect': {'x': 380, 'y': 80, 'width': 300, 'height': 250},
          'text': '拡大',
          'fitMode': zoom ? 'roi' : 'contain',
          if (zoom) 'sourceElementId': 'frame-1',
        },
      ],
    });

String _project({String active = 's1', String title = '検査'}) => jsonEncode({
  'activeSlideId': active,
  'layouts': [
    {'id': 'l1', 'contentMaster': {}},
  ],
  'slides': [
    for (final id in ['s1', 's2'])
      {
        'id': id,
        'layoutId': 'l1',
        'slide': {'title': title, 'bindings': []},
      },
  ],
});

class _Service extends Fake implements ReportService {
  _Service(this.state);
  final AppState state;
  int checks = 0;
  bool warning = true;
  bool fail = false;
  final resets = <(String, String?)>[];

  @override
  Future<Map<String, dynamic>> checkPageFit() async {
    checks++;
    if (fail) throw const FormatException('確認エラー');
    return {
      'pages': 2,
      'issues': [
        if (warning)
          {
            'page': 2,
            'slideId': 's2',
            'target': 'image:frame-1',
            'elementId': 'frame-1',
            'name': '全体画像',
            'text': '長い文章',
            'messages': ['文章が枠に収まりません'],
            'individual': false,
          },
      ],
    };
  }

  @override
  Future<void> resetImagePlacement({
    required String frameId,
    String? slideId,
  }) async {
    resets.add((frameId, slideId));
  }

  @override
  Future<List<Map<String, dynamic>>?> loadThumbnails() async => [];

  @override
  Future<void> activateSlide(String slideId) async {
    state.selectSlide(slideId);
  }

  @override
  dynamic noSuchMethod(Invocation call) => Future<void>.value();
}

void main() {
  late AppState state;
  late _Service service;

  setUp(() {
    state = AppState();
    state.setProject(
      directory: r'C:\tmp',
      projectPath: r'C:\tmp\project.json',
      layoutPath: r'C:\tmp\layout.json',
      pptxPath: r'C:\tmp\layout.pptx',
    );
    state.updateDocuments(layout: _layout(), projectJson: _project());
    state.selectSlide('s1');
    service = _Service(state);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1200, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AppScope(
        state: state,
        service: service,
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> wheel(WidgetTester tester, Offset position, double dy) async {
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: position,
        scrollDelta: Offset(0, dy),
        kind: PointerDeviceKind.mouse,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder board() =>
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SlideBoard');

  for (final master in [true, false]) {
    for (final width in [260.0, 360.0]) {
      testWidgets('${master ? '結果レイアウト' : '展開'} $width：関連項目と配置の初期化', (
        tester,
      ) async {
        state.selectFrame('frame-2');
        await pump(
          tester,
          Align(
            alignment: Alignment.topRight,
            child: SizedBox(
              width: width,
              child: master ? const FindingEditor() : const SlideInspector(),
            ),
          ),
        );
        final kind = find.byKey(const Key('frame-role-dropdown'));
        final source = find.byKey(const Key('zoom-source:frame-2:frame-1'));
        expect(kind, findsOneWidget);
        expect(source, findsOneWidget);
        final kindRect = tester.getRect(kind);
        final sourceRect = tester.getRect(source);
        expect(sourceRect.top, greaterThan(kindRect.bottom));
        expect(sourceRect.top - kindRect.bottom, lessThan(60));
        expect(
          tester.getTopLeft(find.text('画像の枠線')).dy,
          greaterThan(sourceRect.bottom),
        );

        await tap(
          tester,
          find.byKey(const Key('image-placement-reset:frame-2')),
        );
        expect(service.resets, [('frame-2', master ? null : 's1')]);
        await tap(tester, find.byKey(const Key('right-pane-tab:placement')));
        final placement = find.byKey(
          const Key('image-placement-reset:frame-2'),
        );
        expect(placement, findsOneWidget);
        await tap(tester, placement);
        expect(service.resets.length, 2);
        expect(service.resets.last.$1, 'frame-2');
        expect(find.byKey(const Key('format-check-all')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final master in [true, false]) {
    for (final width in [1000.0, 1600.0]) {
      testWidgets('${master ? '結果レイアウト' : '展開'} $width：画面全体のホイールと警告', (
        tester,
      ) async {
        final errors = <FlutterErrorDetails>[];
        final originalOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = originalOnError);
        await pump(
          tester,
          master ? const MasterSlideScreen() : const ExpandScreen(),
          size: Size(width, 900),
        );
        final canvas = find.byKey(
          Key(master ? 'master-canvas' : 'expand-canvas'),
        );
        expect(canvas, findsOneWidget);
        expect(service.checks, 1);
        expect(find.byKey(const Key('format-check-all')), findsNothing);
        final badge = find.byKey(const Key('canvas-violations'));
        expect(badge, findsOneWidget);
        expect(find.text('注意 1 件'), findsOneWidget);
        expect(
          tester.getTopLeft(badge) - tester.getTopLeft(canvas),
          const Offset(8, 8),
        );

        await wheel(tester, tester.getCenter(canvas), -100);
        expect(find.text('125%'), findsOneWidget);
        await wheel(tester, tester.getCenter(canvas), 100);
        expect(find.text('100%'), findsOneWidget);

        final panel = find.byType(master ? FindingEditor : SlideInspector);
        final scrollables = find.descendant(
          of: panel,
          matching: find.byType(Scrollable),
        );
        expect(scrollables, findsWidgets);
        await wheel(tester, tester.getCenter(panel), 100);
        expect(find.text('100%'), findsOneWidget);

        await tap(tester, badge);
        expect(find.byKey(const Key('format-check-dialog')), findsOneWidget);
        await tap(tester, find.byKey(const Key('format-issue:0')));
        expect(state.selectedSlideId, 's2');
        expect(state.selectedFrameId, 'frame-1');
        if (master) expect(state.step, WorkflowStep.expand);
        FlutterError.onError = originalOnError;
        for (final error in errors) {
          final text = error.toString();
          // テスト用フォントで起こる、プレビュー上部のプリセット欄のはみ出し。
          if (text.contains('overflowed') &&
              (text.contains('layout_preset_bar.dart') ||
                  text.contains('expand_screen.dart:198') ||
                  text.contains('master_slide_screen.dart:46'))) {
            continue;
          }
          fail(text);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('ホイールはカーソル位置を中心に拡大縮小し、範囲を制限する', (tester) async {
    final list = ScrollController();
    addTearDown(list.dispose);
    await pump(
      tester,
      Row(
        children: [
          Expanded(child: SlideCanvas(result: _layout())),
          SizedBox(
            width: 300,
            child: Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    key: const Key('list'),
                    controller: list,
                    itemCount: 50,
                    itemBuilder: (_, i) =>
                        SizedBox(height: 40, child: Text('項目 $i')),
                  ),
                ),
                SizedBox(
                  height: 100,
                  child: TextField(
                    key: const Key('input'),
                    maxLines: 3,
                    controller: TextEditingController(
                      text: List.generate(30, (i) => '行 $i').join('\n'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      size: const Size(1200, 600),
    );

    final cursor = const Offset(450, 300);
    final before = tester.getRect(board());
    final relative = Offset(
      (cursor.dx - before.left) / before.width,
      (cursor.dy - before.top) / before.height,
    );
    await wheel(tester, cursor, -300);
    await wheel(tester, cursor, -300);
    expect(find.text('381%'), findsOneWidget);
    var after = tester.getRect(board());
    expect(
      Offset(
        after.left + relative.dx * after.width,
        after.top + relative.dy * after.height,
      ),
      offsetMoreOrLessEquals(cursor, epsilon: 1),
    );

    await wheel(tester, cursor, 100);
    after = tester.getRect(board());
    expect(
      Offset(
        after.left + relative.dx * after.width,
        after.top + relative.dy * after.height,
      ),
      offsetMoreOrLessEquals(cursor, epsilon: 1),
    );

    final zoomed = tester.getRect(board());
    await wheel(tester, tester.getCenter(find.byKey(const Key('list'))), 120);
    expect(list.offset, greaterThan(0));
    expect(tester.getRect(board()), zoomed);

    final input = find.descendant(
      of: find.byKey(const Key('input')),
      matching: find.byType(Scrollable),
    );
    final inputState = tester.state<ScrollableState>(input);
    final inputBefore = inputState.position.pixels;
    await wheel(tester, tester.getCenter(find.byKey(const Key('input'))), 80);
    expect(inputState.position.pixels, isNot(inputBefore));
    expect(tester.getRect(board()), zoomed);

    final horizontal = tester.state<ScrollableState>(
      find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
      ),
    );
    final hBefore = horizontal.position.pixels;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await wheel(tester, cursor, 80);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(horizontal.position.pixels, greaterThan(hBefore));
    expect(tester.getRect(board()).width, closeTo(zoomed.width, 0.01));

    for (var i = 0; i < 10; i++) {
      await wheel(tester, cursor, -300);
    }
    expect(find.text('400%'), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await wheel(tester, cursor, 300);
    }
    expect(find.text('100%'), findsOneWidget);
    await tap(tester, find.byKey(const Key('canvas-zoom-in')));
    expect(find.text('125%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('展開画面の表示時に自動確認し、変更後に警告を更新する', (tester) async {
    final visible = ValueNotifier<bool>(false);
    addTearDown(visible.dispose);
    state.updateDocuments(layout: _layout(violation: true));
    await pump(
      tester,
      ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (context, value, _) => TickerMode(
          enabled: value,
          child: Builder(
            builder: (context) => SlideCanvas(
              result: AppScope.stateOf(context).result,
              fitWarnings: 'expand',
              onSelectFrame: AppScope.stateOf(context).selectFrame,
            ),
          ),
        ),
      ),
      size: const Size(640, 600),
    );
    expect(service.checks, 0);
    visible.value = true;
    await settle(tester);
    expect(service.checks, 1);
    expect(find.text('注意 2 件'), findsOneWidget);

    state.updateDocuments(projectJson: _project(active: 's2'));
    await settle(tester);
    expect(service.checks, 1);

    await tap(tester, find.byKey(const Key('canvas-violations')));
    expect(
      find.byKey(const Key('canvas-violation:unassigned_image:frame-1')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('format-issue:0')), findsOneWidget);
    await tap(tester, find.text('閉じる'));

    service.warning = false;
    state.updateDocuments(
      layout: _layout(),
      projectJson: _project(title: '修正'),
    );
    await settle(tester);
    expect(service.checks, 2);
    expect(find.byKey(const Key('canvas-violations')), findsNothing);

    service.fail = true;
    state.updateDocuments(projectJson: _project(title: '再修正'));
    await settle(tester);
    expect(find.text('注意 1 件'), findsOneWidget);
    await tap(tester, find.byKey(const Key('canvas-violations')));
    expect(find.textContaining('収まりを確認できませんでした'), findsOneWidget);
    service.fail = false;
    await tap(tester, find.text('再確認'));
    expect(find.text('確認が必要な箇所はありません。'), findsOneWidget);
    await tap(tester, find.text('閉じる'));
    expect(find.byKey(const Key('canvas-violations')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
