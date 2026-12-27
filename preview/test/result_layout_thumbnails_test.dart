import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';

class _Service extends Fake implements ReportService {
  final saved = <String>[];

  @override
  Future<void> setFreeText({
    required String textId,
    required String text,
    String? slideId,
  }) async {
    saved.add('$textId=$text');
  }

  @override
  dynamic noSuchMethod(Invocation call) => Future<void>.value();
}

final _shot = GlobalKey();

Future<void> _loadFonts() async {
  final font = File(r'C:\Windows\Fonts\meiryo.ttc');
  if (font.existsSync()) {
    final loader = FontLoader('TestJapanese')
      ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())));
    await loader.load();
  }
  final icons = File(
    r'C:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
  );
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
}

Widget _host(AppState state, _Service service, Widget child) {
  return AppScope(
    state: state,
    service: service,
    child: MaterialApp(
      locale: const Locale('ja'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(fontFamily: 'TestJapanese'),
      home: Scaffold(
        body: RepaintBoundary(key: _shot, child: child),
      ),
    ),
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  final dir = Platform.environment['SRB_SHOT'];
  if (dir == null) return;
  await tester.pump(const Duration(milliseconds: 400));
  await tester.runAsync(() async {
    final boundary =
        _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir${Platform.pathSeparator}$name.png')
        .writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _makeImage(
  String path,
  int width,
  int height,
  Color color,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  canvas.drawCircle(
    Offset(width / 2, height / 2),
    (width < height ? width : height) / 3,
    Paint()..color = Colors.white,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(data!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
}

const _note = PlacedElement(
  elementId: 'note-1',
  kind: 'text',
  roleId: 'note',
  displayName: 'テキスト',
  frame: SlideRect(x: 20, y: 220, width: 360, height: 50),
  contentRect: null,
  text: 'テキスト',
  renderedText: 'テキスト',
  assetPath: null,
  fitMode: 'contain',
  crop: null,
);

void main() {
  late Directory temp;
  late List<File> files;

  setUp(() {
    trayThumbnailSize.value = 2;
    temp = Directory.systemTemp.createTempSync('srb-thumbnails-');
  });
  tearDown(() {
    trayThumbnailSize.value = 2;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    try {
      temp.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows が読み込み中のファイルを保持していても試験結果には影響しない。
    }
  });

  Future<void> waitImages(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }

  testWidgets('一覧は同じ大きさの枠に縦横比を保って画像を収め、大きさを変えられる', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    files = [
      File('${temp.path}${Platform.pathSeparator}wide.png'),
      File('${temp.path}${Platform.pathSeparator}tall.png'),
      File('${temp.path}${Platform.pathSeparator}square.png'),
      File('${temp.path}${Platform.pathSeparator}wide2.png'),
    ];
    await tester.runAsync(() async {
      await _loadFonts();
      await _makeImage(files[0].path, 400, 200, Colors.blue);
      await _makeImage(files[1].path, 150, 300, Colors.green);
      await _makeImage(files[2].path, 200, 200, Colors.orange);
      await _makeImage(files[3].path, 400, 200, Colors.purple);
    });
    final originals = [for (final file in files) file.readAsBytesSync()];

    final state = AppState();
    state.addLibrarySource(
      LibrarySource(
        id: 'src',
        kind: LibrarySourceKind.files,
        label: '画像',
        origin: temp.path,
        groups: [
          LibraryGroup(
            id: 'g',
            label: '全体',
            images: [
              for (var i = 0; i < files.length; i++)
                LibraryImage(
                  id: 'img-$i',
                  name: files[i].uri.pathSegments.last,
                  sourceId: 'src',
                  filePath: files[i].path,
                ),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      _host(
        state,
        _Service(),
        Row(
          children: [
            const SizedBox(width: 340, child: SourceTray(scope: 'master')),
            Expanded(
              child: SlideCanvas(
                result: LayoutResult(
                  schemaVersion: 1,
                  slideWidthPt: 400,
                  slideHeightPt: 300,
                  elements: [
                    PlacedElement(
                      elementId: 'frame-1',
                      kind: 'image_frame',
                      roleId: 'image',
                      displayName: '画像',
                      frame: const SlideRect(
                        x: 50,
                        y: 30,
                        width: 300,
                        height: 150,
                      ),
                      contentRect: const SlideRect(
                        x: 50,
                        y: 30,
                        width: 300,
                        height: 150,
                      ),
                      text: null,
                      assetPath: files[0].path,
                      fitMode: 'contain',
                      crop: null,
                    ),
                    _note,
                  ],
                  violations: const [],
                  skippedElementIds: const [],
                  previewMode: 'content',
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await waitImages(tester);

    Finder tile(int i) => find.byKey(Key('master:img-$i'));

    void checkTiles() {
      final first = tester.getSize(tile(0));
      const ratios = [2.0, 0.5, 1.0, 2.0];
      for (var i = 0; i < 4; i++) {
        if (tile(i).evaluate().isEmpty) continue;
        expect(tester.getSize(tile(i)), first);
        final imageFinder = find.descendant(
          of: tile(i),
          matching: find.byType(Image),
        );
        expect(tester.widget<Image>(imageFinder).fit, BoxFit.contain);
        final raw = tester.widget<RawImage>(
          find.descendant(of: tile(i), matching: find.byType(RawImage)),
        );
        expect(raw.image, isNotNull);
        expect(
          raw.image!.width / raw.image!.height,
          closeTo(ratios[i], 0.03),
        );
      }
    }

    checkTiles();
    final standard = tester.getSize(tile(0));
    await _capture(tester, 'result-layout-thumbnails-standard');

    await tester.tap(find.byKey(const Key('master-thumbnail-smaller')));
    await waitImages(tester);
    final medium = tester.getSize(tile(0));
    expect(medium.width, lessThan(standard.width));

    await tester.tap(find.byKey(const Key('master-thumbnail-smaller')));
    await waitImages(tester);
    expect(tester.getSize(tile(0)).width, lessThan(medium.width));
    checkTiles();
    await _capture(tester, 'result-layout-thumbnails-small');

    final slider = tester.widget<Slider>(
      find.byKey(const Key('master-thumbnail-size')),
    );
    slider.onChanged!(3);
    await waitImages(tester);
    expect(tester.getSize(tile(0)).width, greaterThan(standard.width));
    checkTiles();
    await _capture(tester, 'result-layout-thumbnails-large');

    for (var i = 0; i < files.length; i++) {
      expect(files[i].readAsBytesSync(), originals[i]);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('追加テキストに差し込みボタンが出て、カーソル位置に挿入して保存する', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(_loadFonts);

    final state = AppState();
    state.updateDocuments(
      layout: const LayoutResult(
        schemaVersion: 1,
        slideWidthPt: 400,
        slideHeightPt: 300,
        elements: [
          PlacedElement(
            elementId: 'note-1',
            kind: 'text',
            roleId: 'note',
            displayName: 'テキスト',
            frame: SlideRect(x: 20, y: 220, width: 360, height: 50),
            contentRect: null,
            text: 'テキスト',
            renderedText: '2ページ',
            assetPath: null,
            fitMode: 'contain',
            crop: null,
          ),
        ],
        violations: [],
        skippedElementIds: [],
        previewMode: 'content',
      ),
      projectJson:
          '{"slides":[{"id":"s1","slide":{"title":"t","bindings":[]}}],"assets":[]}',
    );
    state.selectSlide('s1');
    state.selectFrame('note-1');
    final service = _Service();
    await tester.pumpWidget(
      _host(
        state,
        service,
        Row(
          children: [
            Expanded(child: SlideCanvas(result: state.result!)),
            const SizedBox(width: 360, child: SlideInspector()),
          ],
        ),
      ),
    );
    await tester.pump();

    final chips = find.byKey(const Key('shared-token-toolbar'));
    expect(chips, findsOneWidget);
    for (final token in ['page', 'index', 'n', 'group', 'task', 'comment']) {
      expect(
        find.descendant(of: chips, matching: find.text('{$token}')),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: find.byType(SlideCanvas), matching: find.text('2ページ')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('full-text:text:note-1')),
        matching: find.text('2ページ'),
      ),
      findsOneWidget,
    );
    await _capture(tester, 'result-layout-added-text-tokens');

    await tester.tap(find.byKey(const Key('token-chip:page')));
    await tester.pump();
    final field = find.byKey(const Key('free-text:note-1:テキスト'));
    final controller = tester.widget<TextField>(field).controller!;
    expect(controller.text, 'テキスト{page}');
    expect(service.saved.last, 'note-1=テキスト{page}');

    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 4);
    await tester.tap(find.byKey(const Key('token-chip:comment')));
    await tester.pump();
    expect(controller.text, '{comment}{page}');
    expect(service.saved.last, 'note-1={comment}{page}');
    expect(tester.takeException(), isNull);
  });
}
