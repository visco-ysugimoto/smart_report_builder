import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/zoom_gallery.dart';

class RecordingService extends Fake implements ReportService {
  final edits = <Map<Symbol, dynamic>>[];

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #editSlide) {
      edits.add(Map<Symbol, dynamic>.from(call.namedArguments));
      return Future<void>.value();
    }
    return super.noSuchMethod(call);
  }
}

Widget _harness(AppState state, ReportService service, {required Widget body}) {
  return AppScope(
    state: state,
    service: service,
    child: MaterialApp(
      locale: const Locale('ja'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: body),
    ),
  );
}

String _projectJson(String imagePath) => '''
{
  "assets": [
    {"id": "asset-1", "path": ${jsonString(imagePath)}, "widthPx": 100, "heightPx": 80}
  ],
  "slides": [
    {
      "id": "slide-1",
      "name": "スライド1",
      "slide": {
        "title": "一枚目",
        "bindings": [{"elementId": "frame-1", "assetId": "asset-1"}],
        "rois": [
          {
            "id": "roi-1",
            "name": "拡大1",
            "sourceElementId": "frame-1",
            "zoomElementId": "frame-2",
            "x": 0.1,
            "y": 0.2,
            "width": 0.4,
            "height": 0.3,
            "coordSpace": "normalized",
            "sourceAssetId": "asset-1"
          }
        ]
      }
    }
  ]
}
''';

String jsonString(String value) => '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

void main() {
  late Directory temp;
  late File image;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('srb_zoom_');
    image = File('${temp.path}${Platform.pathSeparator}img.png')
      ..writeAsBytesSync([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE, 0x00, 0x00, 0x00,
        0x0C, 0x49, 0x44, 0x41, 0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
        0x00, 0x00, 0x03, 0x00, 0x01, 0x00, 0x05, 0xFE, 0x02, 0xFE, 0x00, 0x00,
        0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  void _open(AppState state) {
    state.setProject(
      directory: temp.path,
      projectPath: '${temp.path}${Platform.pathSeparator}project.json',
      layoutPath: '${temp.path}${Platform.pathSeparator}layout.json',
      pptxPath: '${temp.path}${Platform.pathSeparator}out.pptx',
    );
    state.updateDocuments(projectJson: _projectJson(image.path));
  }

  testWidgets('gallery drag commits the moved region for that page only', (tester) async {
    final state = AppState();
    _open(state);
    final service = RecordingService();
    final entry = zoomEntriesFromProject(state.projectJson, state.projectPath)['frame-2']!.single;
    Rect? committed;
    await tester.pumpWidget(
      _harness(
        state,
        service,
        body: SizedBox(
          width: 320,
          height: 280,
          child: ZoomTile(
            key: const Key('zoom-tile:slide-1:frame-2'),
            entry: entry,
            enabled: true,
            onCommit: (rect) async {
              committed = rect;
              await service.editSlide(
                slideId: entry.slideId,
                zoomRect: (entry.zoomId, rect.left, rect.top, rect.width, rect.height),
                allSlides: false,
              );
            },
            onApplyAll: () async {},
          ),
        ),
      ),
    );
    await tester.pump();

    final region = find.byKey(const Key('zoom-region:slide-1'));
    expect(region, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(region));
    await gesture.moveBy(const Offset(40, 20));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(committed, isNotNull);
    expect(committed!.left, greaterThan(entry.rect.left));
    expect(committed!.top, greaterThan(entry.rect.top));
    expect(service.edits, hasLength(1));
    expect(service.edits.single[#allSlides], isFalse);
    expect(service.edits.single[#slideId], 'slide-1');
  });

  testWidgets('gallery apply-all sends the same region to every page', (tester) async {
    final state = AppState();
    _open(state);
    final service = RecordingService();
    await tester.pumpWidget(
      _harness(state, service, body: const SizedBox(width: 960, height: 640, child: ZoomGalleryDialog())),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('zoom-apply-all:slide-1')));
    await tester.pumpAndSettle();
    expect(service.edits.single[#allSlides], isTrue);
  });

  testWidgets('showZoomGallery keeps AppScope when opened via dialog route', (tester) async {
    final state = AppState();
    _open(state);
    final service = RecordingService();
    // 本番と同じく AppScope を MaterialApp.home 配下に置く。
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AppScope(
          state: state,
          service: service,
          child: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const Key('open-zoom-gallery'),
                onPressed: () => showZoomGallery(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-zoom-gallery')));
    await tester.pumpAndSettle();

    expect(find.text('拡大範囲の一覧'), findsOneWidget);
    expect(find.byKey(const Key('zoom-apply-all:slide-1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('zoom-apply-all:slide-1')));
    await tester.pumpAndSettle();
    expect(service.edits, hasLength(1));
  });
}
