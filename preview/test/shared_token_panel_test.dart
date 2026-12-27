import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';

class _Service extends Fake implements ReportService {
  final headings = <String>[];
  final texts = <String>[];

  @override
  Future<void> setHeading({
    required String frameId,
    required String text,
    String? slideId,
  }) async {
    headings.add('$frameId=$text');
  }

  @override
  Future<void> setFreeText({
    required String textId,
    required String text,
    String? slideId,
  }) async {
    texts.add('$textId=$text');
  }

  @override
  dynamic noSuchMethod(Invocation call) => Future<void>.value();
}

const _tokens = ['page', 'index', 'n', 'group', 'task', 'comment'];

PlacedElement _image(String id, String text) => PlacedElement(
  elementId: id,
  kind: 'image_frame',
  roleId: 'image',
  displayName: id,
  frame: const SlideRect(x: 10, y: 30, width: 180, height: 120),
  contentRect: const SlideRect(x: 10, y: 30, width: 180, height: 120),
  text: text,
  assetPath: null,
  fitMode: 'contain',
  crop: null,
  textAnchor: 'above',
  fontPt: 14,
);

AppState _state() {
  final state = AppState();
  state.updateDocuments(
    layout: LayoutResult(
      schemaVersion: 1,
      slideWidthPt: 400,
      slideHeightPt: 300,
      elements: [
        _image('frame-1', '見出し'),
        _image('frame-2', ''),
        const PlacedElement(
          elementId: 'note-1',
          kind: 'text',
          roleId: 'note',
          displayName: 'テキスト',
          frame: SlideRect(x: 10, y: 200, width: 120, height: 40),
          contentRect: null,
          text: 'メモ',
          assetPath: null,
          fitMode: 'contain',
          crop: null,
        ),
        const PlacedElement(
          elementId: 'text-caption',
          kind: 'text',
          roleId: 'caption',
          displayName: '説明文',
          frame: SlideRect(x: 10, y: 250, width: 300, height: 40),
          contentRect: null,
          text: '見解',
          assetPath: null,
          fitMode: 'contain',
          crop: null,
        ),
      ],
      violations: const [],
      skippedElementIds: const [],
      previewMode: 'content',
    ),
    projectJson:
        '{"slides":[{"id":"s1","slide":{"title":"タイトル","bindings":[{"elementId":"text-caption","text":"見解"}]}}],"assets":[]}',
  );
  state.selectSlide('s1');
  state.selectFrame(null);
  return state;
}

void main() {
  for (final master in [true, false]) {
    for (final width in [360.0, 260.0]) {
      testWidgets(
        '共通の差し込みボタンは選択を切り替えても同じ位置にある '
        '${master ? '結果レイアウト' : '展開'} ${width.toInt()}',
        (tester) async {
          tester.view.physicalSize = const Size(1000, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final shotDir = Platform.environment['SRB_SHOT'];
          if (shotDir != null) {
            await tester.runAsync(() async {
              final font = File(r'C:\Windows\Fonts\meiryo.ttc');
              final loader = FontLoader('TestJapanese')
                ..addFont(
                  Future.value(ByteData.sublistView(font.readAsBytesSync())),
                );
              await loader.load();
              final icons = File(
                r'C:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
              );
              if (icons.existsSync()) {
                final iconLoader = FontLoader('MaterialIcons')
                  ..addFont(
                    Future.value(
                      ByteData.sublistView(icons.readAsBytesSync()),
                    ),
                  );
                await iconLoader.load();
              }
            });
          }

          final state = _state();
          final service = _Service();
          final shot = GlobalKey();
          await tester.pumpWidget(
            AppScope(
              state: state,
              service: service,
              child: MaterialApp(
                locale: const Locale('ja'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: shotDir == null
                    ? AppTheme.light()
                    : AppTheme.light().copyWith(
                        textTheme: AppTheme.light().textTheme.apply(
                          fontFamily: 'TestJapanese',
                        ),
                      ),
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: RepaintBoundary(
                      key: shot,
                      child: SizedBox(
                        width: width,
                        height: 760,
                        child: master
                            ? const FindingEditor()
                            : const SlideInspector(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          List<Rect> positions() {
            final toolbar = find.byKey(const Key('shared-token-toolbar'));
            expect(toolbar, findsOneWidget);
            return [
              tester.getRect(toolbar),
              for (final token in _tokens) ...[
                tester.getRect(
                  find.descendant(
                    of: toolbar,
                    matching: find.byKey(Key('token-chip:$token')),
                  ),
                ),
              ],
            ];
          }

          final initial = positions();

          Future<void> capture(String name) async {
            if (shotDir == null || !master || width != 360) return;
            await tester.pumpAndSettle();
            await tester.runAsync(() async {
              final boundary =
                  shot.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final image = await boundary.toImage(pixelRatio: 1.5);
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              File('$shotDir${Platform.pathSeparator}$name.png')
                  .writeAsBytesSync(data!.buffer.asUint8List());
              image.dispose();
            });
          }

          Future<void> select(
            String? id, {
            SelectedPart part = SelectedPart.frame,
          }) async {
            FocusManager.instance.primaryFocus?.unfocus();
            state.selectFrame(id, part: part);
            await tester.pumpAndSettle();
            expect(positions(), initial);
            expect(tester.takeException(), isNull);
          }

          String textOf(String key) => tester
              .widget<TextField>(find.byKey(Key(key)))
              .controller!
              .text;

          Future<void> insert(String token) async {
            await tester.tap(find.byKey(Key('token-chip:$token')));
            await tester.pumpAndSettle();
          }

          await capture('insert-buttons-template');
          final titleKey = master ? 'finding-title' : 'inspector-title';
          final captionKey = master ? 'finding-caption' : 'inspector-finding';
          await tester.tap(find.byKey(Key(titleKey)));
          await tester.pumpAndSettle();
          final title = tester
              .widget<TextField>(find.byKey(Key(titleKey)))
              .controller!;
          title.selection = TextSelection.collapsed(offset: title.text.length);
          final beforeTitle = title.text;
          await insert('page');
          expect(textOf(titleKey), '$beforeTitle{page}');

          await tester.tap(find.byKey(Key(captionKey)));
          await tester.pumpAndSettle();
          final caption = tester
              .widget<TextField>(find.byKey(Key(captionKey)))
              .controller!;
          caption.selection = TextSelection.collapsed(
            offset: caption.text.length,
          );
          final beforeCaption = caption.text;
          await insert('comment');
          expect(textOf(captionKey), '$beforeCaption{comment}');
          expect(textOf(titleKey), '$beforeTitle{page}');
          expect(find.byKey(const Key('token-chip:file')), findsOneWidget);
          expect(positions(), initial);

          await select('text-caption');
          final selectedCaption = tester
              .widget<TextField>(find.byKey(Key(captionKey)))
              .controller!;
          selectedCaption.selection = const TextSelection.collapsed(offset: 0);
          final captionBefore = selectedCaption.text;
          await insert('index');
          expect(selectedCaption.text, '{index}$captionBefore');
          await capture('insert-buttons-caption');

          await select('frame-1', part: SelectedPart.heading);
          await insert('page');
          expect(textOf('frame-heading:frame-1:見出し'), '見出し{page}');
          expect(service.headings.last, 'frame-1=見出し{page}');
          await capture('insert-buttons-heading');

          await select('frame-2');
          await insert('group');
          expect(textOf('frame-heading:frame-2:'), '{group}');
          expect(service.headings.last, 'frame-2={group}');
          await capture('insert-buttons-image');

          await select('note-1');
          await insert('task');
          expect(textOf('free-text:note-1:メモ'), 'メモ{task}');
          expect(service.texts.last, 'note-1=メモ{task}');
          await capture('insert-buttons-text');

          await select(null);
          await state.flushSlideEdit();
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 2));
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
