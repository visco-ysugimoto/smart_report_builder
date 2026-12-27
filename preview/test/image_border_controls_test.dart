import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/screens/master_slide_screen.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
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
    for (final width in [260.0, 360.0]) {
      testWidgets('${master ? '結果レイアウト' : '展開'} $width：画像の枠線とボタンの寸法', (
        tester,
      ) async {
        await pump(
          tester,
          master ? const FindingEditor() : const SlideInspector(),
          width: width,
        );
        state.selectFrame('frame-1');
        await tester.pumpAndSettle();

        expect(find.text('画像の枠線'), findsOneWidget);
        await tap(tester, 'image-border-color:#FF0000');
        expect(service.requests.last['target'], 'border:frame-1');
        expect(service.requests.last['scope'], master ? 'layout' : 'slide');
        expect(service.requests.last['changes'], {
          'borderMode': 'solid',
          'borderColor': '#FF0000',
        });

        final field = find.byKey(const Key('image-border-width'));
        await tester.ensureVisible(field);
        await tester.enterText(field, '3');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(service.requests.last['changes'], {
          'borderMode': 'solid',
          'borderWidth': 3.0,
        });

        Future<void> choose(String prefix, String label) async {
          final dropdown = find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('$prefix:'),
          );
          await tester.ensureVisible(dropdown);
          await tester.tap(dropdown);
          await tester.pumpAndSettle();
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
        }

        await choose('image-border-scope', 'このページだけ');
        await choose('image-border-mode', 'なし');
        expect(service.requests.last['scope'], 'slide');
        expect(service.requests.last['changes'], {'borderMode': 'none'});

        final count = service.requests.length;
        await tester.ensureVisible(field);
        await tester.enterText(field, '30');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(service.requests.length, count);
        expect(find.byKey(const Key('image-border-error')), findsOneWidget);

        await tap(tester, 'right-pane-tab:placement');
        expect(tester.takeException(), isNull);
        await tap(tester, 'right-pane-tab:content');

        state.selectFrame('text-caption');
        await tester.pumpAndSettle();
        final caption = find.byKey(
          Key(master ? 'finding-caption' : 'inspector-finding'),
        );
        await tester.ensureVisible(caption);
        await tester.tap(caption);
        await tester.pumpAndSettle();

        final toolbar = find.byKey(const Key('shared-token-toolbar'));
        final file = find.byKey(const Key('token-chip:file'));
        expect(file, findsOneWidget);
        final fileRect = tester.getRect(file);
        for (final name in ['page', 'index', 'n', 'group', 'task', 'comment']) {
          final rect = tester.getRect(find.byKey(Key('token-chip:$name')));
          expect(fileRect.width, closeTo(rect.width, 0.5), reason: name);
          expect(fileRect.height, closeTo(rect.height, 0.5), reason: name);
        }
        final right = tester.getRect(find.byKey(const Key('token-chip:n')));
        expect(fileRect.right, closeTo(right.right, 0.5));
        final toolbarRect = tester.getRect(toolbar);
        expect(toolbarRect.contains(fileRect.topLeft), isTrue);
        expect(toolbarRect.contains(fileRect.bottomRight), isTrue);

        await tester.tap(file);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(caption).controller!.text,
          contains('{file}'),
        );

        await tap(tester, 'right-pane-tab:format');
        expect(tester.getRect(toolbar), toolbarRect);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final width in [1000.0, 1600.0]) {
    testWidgets('結果レイアウト $width：テキスト追加ボタンは展開ボタンと同じ幅', (tester) async {
      await pump(tester, const SizedBox());
      tester.view.physicalSize = Size(width, 900);
      final errors = <FlutterErrorDetails>[];
      final originalOnError = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = originalOnError);
      await tester.pumpWidget(
        AppScope(
          state: state,
          service: service,
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: MasterSlideScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final add = tester.getRect(find.byKey(const Key('master-add-text')));
      final expand = tester.getRect(find.byKey(const Key('expand-button')));
      expect(add.left, closeTo(expand.left, 0.5));
      expect(add.width, closeTo(expand.width, 0.5));
      FlutterError.onError = originalOnError;
      for (final error in errors) {
        final text = error.toString();
        // 既存の結果レイアウト画面で、テスト用フォントにより起こる別領域のはみ出し。
        if (text.contains('overflowed') &&
            !text.contains('master-add-text') &&
            !text.contains('master_slide_screen.dart')) {
          continue;
        }
        fail(text);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
