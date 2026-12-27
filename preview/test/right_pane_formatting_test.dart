import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
import 'package:smart_report_preview/widgets/formatted_slide_text.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';

final _long = '長い日本語の文章です。' * 20;

Map<String, dynamic> _format() => {
  'font': 'Meiryo',
  'fontPt': 12.0,
  'bold': true,
  'color': '#AA0000',
  'align': 'center',
  'lineSpacing': 1.25,
  'padding': [3.0, 2.0, 4.0, 2.0],
  'heightMode': 'fixed',
  'anchor': 'top',
  'paragraphs': [
    ['1ページ目の見解', '二行目'],
  ],
  'neededHeight': 34.0,
  'overflow': true,
};

LayoutResult _layout() => LayoutResult.fromJson({
  'schemaVersion': 1,
  'slideWidthPt': 720,
  'slideHeightPt': 540,
  'previewMode': 'content',
  'violations': [],
  'titleText': '検査 1',
  'titleFrame': {'x': 20, 'y': 8, 'width': 600, 'height': 30},
  'titleFormat': {
    ..._format(),
    'paragraphs': [
      ['検査 1'],
    ],
    'overflow': false,
  },
  'elements': [
    {
      'elementId': 'frame-1',
      'kind': 'image_frame',
      'roleId': 'image',
      'displayName': '全体画像',
      'frame': {'x': 20, 'y': 80, 'width': 300, 'height': 250},
      'contentRect': {'x': 20, 'y': 80, 'width': 300, 'height': 250},
      'text': '{page} 見出し',
      'renderedText': '1 見出し',
      'labelFrame': {'x': 20, 'y': 55, 'width': 300, 'height': 25},
      'fitMode': 'contain',
      'textFormat': {
        ..._format(),
        'paragraphs': [
          ['1 見出し'],
        ],
      },
    },
    {
      'elementId': 'text-caption',
      'kind': 'text',
      'roleId': 'caption',
      'displayName': '説明',
      'frame': {'x': 20, 'y': 400, 'width': 680, 'height': 80},
      'text': '{page}ページ目の見解',
      'renderedText': _long,
      'fitMode': 'contain',
      'textFormat': _format(),
    },
  ],
});

class _Service extends Fake implements ReportService {
  _Service(this.state);
  final AppState state;
  final requests = <Map<String, Object?>>[];
  bool impact = false;

  @override
  Future<Map<String, dynamic>> textFormat(Map<String, Object?> request) async {
    requests.add(Map.of(request));
    if (request['action'] == 'check') {
      return {
        'pages': 2,
        'issues': [
          {
            'page': 2,
            'slideId': 's2',
            'target': 'text:text-caption',
            'elementId': 'text-caption',
            'name': '見解',
            'text': _long,
            'messages': ['文章が枠に収まりません'],
            'individual': false,
          },
        ],
      };
    }
    if (impact && request['approved'] == null) {
      return {
        'needsConfirmation': true,
        'signature': 'sig-${request['scope']}',
        'impacts': [
          {
            'page': 1,
            'slideId': 's1',
            'images': [
              {
                'id': 'frame-1',
                'name': '全体画像',
                'before': {'x': 20, 'y': 80, 'width': 300, 'height': 250},
                'after': {'x': 20, 'y': 80, 'width': 240, 'height': 200},
                'scalePercent': 80,
              },
            ],
            'overlaps': [],
          },
        ],
      };
    }
    return {
      'applied': [1],
      'protected': [],
      'impacts': [],
    };
  }

  @override
  Future<Map<String, dynamic>> checkPageFit() => textFormat({'action': 'check'});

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

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    double width = 260,
    bool canvas = false,
  }) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    state = AppState();
    state.setProject(
      directory: r'C:\tmp',
      projectPath: r'C:\tmp\project.json',
      layoutPath: r'C:\tmp\layout.json',
      pptxPath: r'C:\tmp\layout.pptx',
    );
    state.updateDocuments(
      layout: _layout(),
      projectJson: jsonEncode({
        'layouts': [
          {'id': 'l1', 'contentMaster': {}},
        ],
        'slides': [
          {
            'id': 's1',
            'layoutId': 'l1',
            'slide': {
              'title': '検査 1',
              'bindings': [],
              'textFormats': {
                'text:text-caption': {'bold': true},
              },
            },
          },
          {
            'id': 's2',
            'layoutId': 'l1',
            'slide': {'title': '検査 2', 'bindings': []},
          },
        ],
      }),
    );
    state.selectSlide('s1');
    service = _Service(state);
    await tester.pumpWidget(
      AppScope(
        state: state,
        service: service,
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: canvas
                ? child
                : Align(
                    alignment: Alignment.topRight,
                    child: SizedBox(width: width, height: 760, child: child),
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final master in [true, false]) {
    final name = master ? '結果レイアウト' : '展開';
    testWidgets('$name：狭い幅で3タブを切り替え、差し込み欄を固定する', (tester) async {
      await pump(
        tester,
        master ? const FindingEditor() : const SlideInspector(),
      );
      expect(tester.takeException(), isNull);
      final toolbar = find.byKey(const Key('shared-token-toolbar'));
      final before = tester.getRect(toolbar);
      expect(find.byKey(const Key('content-heading:frame-1')), findsOneWidget);
      expect(
        tester.widget<SelectableText>(
          find.byKey(const Key('full-text:text:text-caption')),
        ).data,
        _long,
      );

      await tap(tester, 'right-pane-tab:format');
      expect(find.byKey(const Key('format-size')), findsOneWidget);
      expect(find.byKey(const Key('format-individual-note')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('format-size')));
      await tester.enterText(find.byKey(const Key('format-size')), '15.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(service.requests.last['changes'], {'fontPt': 15.5});
      expect(service.requests.last['scope'], master ? 'layout' : 'slide');

      await tester.enterText(find.byKey(const Key('format-size')), '999');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('4〜200'), findsOneWidget);

      await tap(tester, 'right-pane-tab:placement');
      expect(find.byKey(const Key('placement-padding:0')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('placement-rect:0')));
      await tester.enterText(find.byKey(const Key('placement-rect:0')), '30');
      await tap(tester, 'placement-rect:apply');
      final rect = (service.requests.last['changes'] as Map)['rect'] as Map;
      expect(rect['x'], 30);
      expect(tester.getRect(toolbar), before);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const Key('token-chip:page')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('right-pane-content')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('画像への影響を確認して、このページだけに適用する', (tester) async {
    await pump(tester, const FindingEditor());
    service.impact = true;
    await tap(tester, 'right-pane-tab:placement');
    await tap(tester, 'placement-adjust-images');
    expect(find.byKey(const Key('format-impact-dialog')), findsOneWidget);
    expect(find.textContaining('80%'), findsOneWidget);
    await tap(tester, 'format-impact-slide');
    expect(service.requests.last['scope'], 'slide');
    expect(service.requests.last['approved'], 'sig-slide');
    expect(tester.takeException(), isNull);
  });

  testWidgets('全ページ確認から該当ページへ移動する', (tester) async {
    await pump(
      tester,
      Row(
        children: [
          Expanded(
            child: Builder(
              builder: (context) => SlideCanvas(
                result: AppScope.stateOf(context).result,
                fitWarnings: 'master',
              ),
            ),
          ),
          const SizedBox(width: 260, child: FindingEditor()),
        ],
      ),
      canvas: true,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('format-check-all')), findsNothing);
    await tap(tester, 'canvas-violations');
    expect(find.byKey(const Key('format-check-dialog')), findsOneWidget);
    await tap(tester, 'format-issue:0');
    expect(state.selectedSlideId, 's2');
    expect(state.step, WorkflowStep.expand);
    expect(tester.takeException(), isNull);
  });

  testWidgets('プレビューは確定した書式と改行で描く', (tester) async {
    await pump(tester, SlideCanvas(result: _layout()), canvas: true);
    final caption = find.byKey(const Key('formatted-text:text-caption'));
    expect(caption, findsOneWidget);
    final texts = tester
        .widgetList<Text>(
          find.descendant(of: caption, matching: find.byType(Text)),
        )
        .toList();
    expect(texts.map((t) => t.data), ['1ページ目の見解', '二行目']);
    expect(texts.first.style!.fontFamily, 'Meiryo');
    expect(texts.first.style!.fontWeight, FontWeight.w700);
    expect(find.byType(FormattedSlideText), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}
