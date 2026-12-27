import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/widgets/image_border.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';

void main() {
  late Directory dir;
  late String first;
  late String second;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('srb-refresh-');
    first = '${dir.path}${Platform.pathSeparator}first.png';
    second = '${dir.path}${Platform.pathSeparator}second.png';
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAABAAAAAMCAIAAADkharWAAAAGklEQVR4nGM8ISfHQApgIkk1w6gG4sBwCFYAccwBHJbhmaEAAAAASUVORK5CYII=';
    File(first).writeAsBytesSync(base64Decode(png));
    File(second).writeAsBytesSync(base64Decode(png));
  });

  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows が画像を開いている場合は残す。
    }
  });

  LayoutResult layout({
    String? path,
    double width = 300,
    bool title = false,
    bool extra = false,
    bool cropped = false,
    Map<String, dynamic>? border,
  }) {
    Map<String, dynamic> image(String id, String file, double x) => {
      'elementId': id,
      'kind': 'image_frame',
      'roleId': 'image',
      'displayName': id,
      'frame': {'x': x, 'y': 80, 'width': width, 'height': 220},
      'contentRect': {'x': x, 'y': 80, 'width': width, 'height': 220},
      'assetPath': file,
      'fitMode': cropped ? 'roi' : 'contain',
      if (cropped) 'crop': {'x': 0.1, 'y': 0.1, 'width': 0.8, 'height': 0.8},
      'imageBorder': ?border,
    };
    return LayoutResult.fromJson({
      'schemaVersion': 1,
      'slideWidthPt': 720,
      'slideHeightPt': 540,
      'previewMode': 'content',
      'violations': [],
      'chromeImage': second,
      if (title) 'titleText': '検査',
      if (title) 'titleFrame': {'x': 20, 'y': 8, 'width': 600, 'height': 30},
      'elements': [
        if (extra)
          {
            'elementId': 'note',
            'kind': 'text',
            'roleId': 'note',
            'displayName': 'テキスト',
            'frame': {'x': 20, 'y': 400, 'width': 200, 'height': 40},
            'text': '追加',
            'fitMode': 'contain',
          },
        image('frame-1', path ?? first, 20),
        image('frame-2', second, 380),
      ],
    });
  }

  Future<void> pump(
    WidgetTester tester,
    LayoutResult result, {
    String? selected,
    double width = 1000,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SlideCanvas(result: result, selectedFrameId: selected),
        ),
      ),
    );
  }

  Future<void> settleImages(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
  }

  List<int> colors(WidgetTester tester) {
    final result = <int>[];
    for (final raw in tester.widgetList<RawImage>(find.byType(RawImage))) {
      final image = raw.image;
      if (image != null) result.add(image.width);
    }
    return result;
  }

  int blank(WidgetTester tester) => tester
      .widgetList<RawImage>(find.byType(RawImage))
      .where((raw) => raw.image == null)
      .length;

  int visible(WidgetTester tester) => colors(tester).length;

  testWidgets('同じ画像の解像度変更と選択で表示を保ち、別画像は直ちに切り替える', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();

    await pump(tester, layout());
    await settleImages(tester);
    expect(visible(tester), 3);

    final report = <String>[];
    Future<void> check(
      String name,
      LayoutResult next, {
      String? selected,
      double width = 1000,
    }) async {
      await pump(tester, next, selected: selected, width: width);
      report.add('$name: visible=${visible(tester)} blank=${blank(tester)}');
      expect(visible(tester), 3, reason: name);
      expect(blank(tester), 0, reason: name);
      await settleImages(tester);
    }

    await check('select', layout(), selected: 'frame-1');
    await check('deselect', layout());
    await check('resize', layout(width: 320));
    await check('insert text', layout(width: 320, extra: true, title: true));
    await check(
      'window',
      layout(width: 320, extra: true, title: true),
      width: 900,
    );
    // ignore: avoid_print
    print('REFRESH ${report.join('; ')}');

    final third = '${dir.path}${Platform.pathSeparator}third.png';
    await tester.runAsync(() => File(second).copy(third));
    await pump(tester, layout(path: third, width: 320), width: 900);
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    final replaced = images.where((image) => image.key == ValueKey(third));
    expect(replaced, hasLength(1));
    final raw = tester.widget<RawImage>(
      find.descendant(
        of: find.byWidget(replaced.single),
        matching: find.byType(RawImage),
      ),
    );
    expect(raw.image, isNull, reason: '別の画像に切り替えた直後は前の画像を表示しない');
    await settleImages(tester);
    expect(visible(tester), 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('拡大画像も同じファイルの間は表示を保つ', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await pump(tester, layout(cropped: true));
    await settleImages(tester);
    expect(visible(tester), 3);
    await pump(tester, layout(cropped: true, width: 330));
    expect(visible(tester), 3);
    expect(blank(tester), 0);
    await settleImages(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('画像の枠線を変えても画像の表示寸法は変わらない', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pump(
      tester,
      layout(
        border: {
          'mode': 'none',
          'color': '#000000',
          'width': 1,
          'style': 'solid',
        },
      ),
    );
    await settleImages(tester);
    final image = find.byWidgetPredicate(
      (w) => w is Image && w.key == ValueKey(first),
    );
    final before = tester.getRect(image);
    await pump(
      tester,
      layout(
        border: {
          'mode': 'solid',
          'color': '#FF0000',
          'width': 4,
          'style': 'dash',
        },
      ),
    );
    expect(tester.getRect(image), before);
    final painter =
        tester
                .widget<CustomPaint>(
                  find.byKey(const Key('image-border:frame-1')),
                )
                .painter!
            as ImageBorderPainter;
    expect(painter.border['color'], '#FF0000');
    expect(painter.border['width'], 4);
    await settleImages(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('スライド更新の描画時間', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pump(tester, layout());
    await settleImages(tester);
    final samples = <double>[];
    for (var run = 0; run < 5; run++) {
      final watch = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        await pump(tester, layout(extra: i.isOdd));
      }
      watch.stop();
      samples.add(watch.elapsedMicroseconds / 1000 / 20);
    }
    samples.sort();
    // ignore: avoid_print
    print(
      'BENCH median=${samples[2].toStringAsFixed(2)} ms samples=${samples.map((e) => e.toStringAsFixed(2)).join(',')}',
    );
    expect(tester.takeException(), isNull);
  });
}
