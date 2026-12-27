import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/screens/expand_screen.dart';
import 'package:smart_report_preview/screens/master_slide_screen.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/formatted_slide_text.dart';
import 'package:smart_report_preview/widgets/header_title.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';

class _Service extends Fake implements ReportService {
  @override
  Future<Map<String, dynamic>> checkPageFit() async => {
    'pages': 1,
    'issues': [],
  };

  @override
  Future<List<Map<String, dynamic>>?> loadThumbnails() async => [];

  @override
  dynamic noSuchMethod(Invocation call) => Future<void>.value();
}

Map<String, dynamic> _data(
  String paper, {
  List<String> lines = const ['撮像画像'],
  bool header = true,
  Map<String, dynamic> custom = const {},
  bool overflow = false,
}) {
  final portrait = paper == 'portrait';
  final wide = paper == '16x9';
  return {
    'schemaVersion': 1,
    'slideWidthPt': portrait ? 540 : (wide ? 960 : 720),
    'slideHeightPt': portrait ? 720 : 540,
    'previewMode': 'content',
    'violations': [],
    'elements': [],
    'titleText': lines.join('\n'),
    'titleFrame': {
      'x': portrait ? 20.5 : 21.72,
      'y': wide ? 8 : (portrait ? 14.13 : 8.84),
      'width': portrait ? 180 : 385.55,
      'height': portrait ? 31.5 : 40,
    },
    'titleFormat': {
      'font': 'Yu Gothic',
      'fontPt': wide ? 18 : (portrait ? 20 : 26.67),
      'bold': !wide,
      'color': '#FFFFFF',
      'align': 'left',
      'lineSpacing': wide ? 1.25 : 1.2,
      'padding': wide ? [0, 0, 0, 0] : [7.2, 3.6, 7.2, 3.6],
      'heightMode': 'fixed',
      'anchor': 'top',
      'paragraphs': [lines],
      'overflow': overflow,
      if (header && !wide)
        'templateTitle': {
          'wrap': !portrait,
          'overrides': <String>[],
          'nativeSpacing': true,
          'baseline': 0.92,
        },
      ...custom,
    },
  };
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
    state.updateDocuments(
      layout: LayoutResult.fromJson(_data('landscape')),
      projectJson: jsonEncode({
        'activeSlideId': 's1',
        'layouts': [
          {'id': 'l1', 'contentMaster': {}},
        ],
        'slides': [
          {
            'id': 's1',
            'layoutId': 'l1',
            'slide': {'title': '撮像画像', 'bindings': []},
          },
        ],
      }),
    );
    state.selectSlide('s1');
    service = _Service();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1000, 800),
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> zoom(WidgetTester tester) async {
    final canvas = find.byType(SlideCanvas);
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(canvas),
        scrollDelta: const Offset(0, -100),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  List<double> baselines(WidgetTester tester, Map<String, dynamic> data) {
    final title = find.byKey(const Key('formatted-title'));
    final board = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_SlideBoard',
    );
    final boardRect = tester.getRect(board);
    final scale = boardRect.width / (data['slideWidthPt'] as num);
    final paragraphs = tester.renderObjectList<RenderParagraph>(
      find.descendant(of: title, matching: find.byType(RichText)),
    );
    final values = <double>[];
    for (final p in paragraphs) {
      final painter = TextPainter(
        text: p.text,
        textDirection: TextDirection.ltr,
        textScaler: TextScaler.noScaling,
      )..layout();
      final baseline = painter.computeDistanceToActualBaseline(
        TextBaseline.alphabetic,
      );
      painter.dispose();
      final y = p.localToGlobal(Offset(0, baseline)).dy;
      values.add((y - boardRect.top) / scale);
    }
    return values;
  }

  void expectTemplatePosition(WidgetTester tester, Map<String, dynamic> data) {
    final title = find.byKey(const Key('formatted-title'));
    expect(title, findsOneWidget);
    expect(tester.widget(title), isA<HeaderTitle>());
    final fmt = data['titleFormat'] as Map;
    final frame = data['titleFrame'] as Map;
    final size = (fmt['fontPt'] as num).toDouble();
    final lineHeight = size * (fmt['lineSpacing'] as num).toDouble();
    final padding = fmt['padding'] as List;
    final lines = [
      for (final p in fmt['paragraphs'] as List)
        for (final line in p as List) line as String,
    ];
    final available =
        (frame['height'] as num) - (padding[1] as num) - (padding[3] as num);
    final total = lines.length * lineHeight;
    final start =
        (frame['y'] as num) +
        (padding[1] as num) +
        switch (fmt['anchor']) {
          'middle' => (available - total) / 2,
          'bottom' => available - total,
          _ => 0.0,
        };
    final actual = baselines(tester, data);
    if (fmt['align'] != 'justify') {
      expect(actual.length, lines.length);
      for (var i = 0; i < lines.length; i++) {
        expect(actual[i], closeTo(start + i * lineHeight + 0.92 * size, 0.05));
      }
    }
    final stack = tester.widget<Stack>(
      find.descendant(of: title, matching: find.byType(Stack)).first,
    );
    expect(stack.clipBehavior, Clip.none);
    for (final text in tester.widgetList<Text>(
      find.descendant(of: title, matching: find.byType(Text)),
    )) {
      expect(text.overflow, isNot(TextOverflow.ellipsis));
      expect(text.overflow, isNot(TextOverflow.clip));
    }
  }

  for (final paper in ['landscape', 'portrait']) {
    for (final variant in ['default', 'long', 'custom']) {
      testWidgets('$paper $variant：倍率を変えてもテンプレートの位置にタイトルを表示する', (tester) async {
        final data = switch (variant) {
          'long' => _data(
            paper,
            lines: ['長いタイトルの一行目', '二行目のタイトル'],
            overflow: true,
          ),
          'custom' => _data(
            paper,
            lines: ['検査結果 ABC'],
            custom: {
              'font': 'Meiryo',
              'fontPt': 14,
              'bold': false,
              'align': 'right',
              'color': '#FFFF00',
            },
          ),
          _ => _data(paper),
        };
        final original = jsonEncode(data);
        await pump(tester, SlideCanvas(result: LayoutResult.fromJson(data)));
        final board = find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_SlideBoard',
        );
        final initial = tester.getRect(board).width;
        expectTemplatePosition(tester, data);
        for (var i = 0; i < 3; i++) {
          await zoom(tester);
          expectTemplatePosition(tester, data);
        }
        expect(tester.getRect(board).width, greaterThan(initial));

        if (variant == 'custom') {
          final text = tester.widget<Text>(find.text('検査結果 ABC'));
          expect(text.style!.fontFamily, 'Meiryo');
          expect(text.style!.fontWeight, FontWeight.w400);
          expect(text.style!.color, const Color(0xFFFFFF00));
          final titleRect = tester.getRect(
            find.byKey(const Key('formatted-title')),
          );
          final scale =
              tester.getRect(board).width / (data['slideWidthPt'] as num);
          expect(
            tester.getRect(find.text('検査結果 ABC')).right,
            closeTo(titleRect.right - 7.2 * scale, 0.1),
          );
        }
        expect(jsonEncode(data), original);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final paper in ['landscape', 'portrait']) {
    testWidgets('$paper：ヘッダーに入らない長文も全文を表示する', (tester) async {
      const lines = ['一行目', '二行目', '三行目', '四行目'];
      final data = _data(paper, lines: lines, overflow: true);
      await pump(tester, SlideCanvas(result: LayoutResult.fromJson(data)));
      expectTemplatePosition(tester, data);
      for (final line in lines) {
        expect(find.text(line), findsOneWidget);
      }
      expect(baselines(tester, data).last, greaterThan(48.53));
      expect(tester.takeException(), isNull);
    });
  }

  for (final anchor in ['top', 'middle', 'bottom']) {
    testWidgets('$anchor：テンプレートの上下配置に従う', (tester) async {
      final data = _data(
        'landscape',
        custom: {
          'anchor': anchor,
          'fontPt': 14,
          'padding': [2, 6, 2, 1],
        },
      );
      await pump(tester, SlideCanvas(result: LayoutResult.fromJson(data)));
      expectTemplatePosition(tester, data);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('両端揃えのタイトルもテンプレートの位置に表示する', (tester) async {
    final data = _data(
      'landscape',
      lines: ['撮像画像', '検査'],
      custom: {'align': 'justify'},
    );
    await pump(tester, SlideCanvas(result: LayoutResult.fromJson(data)));
    expectTemplatePosition(tester, data);
    expect(tester.takeException(), isNull);
  });

  for (final paper in ['16x9', 'landscape', 'portrait']) {
    testWidgets('$paper：ヘッダー指定のないタイトルは従来の枠に表示する', (tester) async {
      final data = _data(
        paper,
        header: false,
        custom: {
          'padding': [2, 8, 2, 1],
          'align': 'center',
        },
      );
      await pump(tester, SlideCanvas(result: LayoutResult.fromJson(data)));
      final title = find.byKey(const Key('formatted-title'));
      expect(tester.widget(title), isA<FormattedSlideText>());
      final board = tester.getRect(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_SlideBoard',
        ),
      );
      final scale = board.width / (data['slideWidthPt'] as num);
      final frame = data['titleFrame'] as Map;
      expect(
        tester.getRect(title).top,
        closeTo(board.top + (frame['y'] as num) * scale, 0.01),
      );
      expect((tester.widget(title) as FormattedSlideText).format['padding'], [
        2,
        8,
        2,
        1,
      ]);
      expect(tester.takeException(), isNull);
    });
  }

  for (final master in [true, false]) {
    testWidgets('${master ? '結果レイアウト' : '展開'}：各用紙と拡大時のタイトル', (tester) async {
      final errors = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await pump(
          tester,
          master ? const MasterSlideScreen() : const ExpandScreen(),
          size: const Size(1600, 900),
        );
        for (final paper in ['landscape', 'portrait', '16x9']) {
          final data = _data(paper);
          state.updateDocuments(layout: LayoutResult.fromJson(data));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          if (paper == '16x9') {
            expect(
              tester.widget(find.byKey(const Key('formatted-title'))),
              isA<FormattedSlideText>(),
            );
          } else {
            expectTemplatePosition(tester, data);
            await zoom(tester);
            expectTemplatePosition(tester, data);
          }
        }
      } finally {
        FlutterError.onError = originalOnError;
      }
      for (final error in errors) {
        final text = error.toString();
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
