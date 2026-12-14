import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';

void main() {
  testWidgets('a filled image frame still accepts another library image', (
    tester,
  ) async {
    String? droppedFrameId;
    LibraryImage? droppedImage;
    const next = LibraryImage(
      id: 'lib-2',
      name: 'next.png',
      sourceId: 'src',
      filePath: 'next.png',
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Row(
            children: [
              Draggable<LibraryImage>(
                key: const Key('library-drag'),
                data: next,
                feedback: const SizedBox(width: 24, height: 24),
                child: const SizedBox(
                  key: Key('library-source'),
                  width: 40,
                  height: 40,
                  child: ColoredBox(color: Colors.blue),
                ),
              ),
              Expanded(
                child: SizedBox(
                  width: 400,
                  height: 400,
                  child: SlideCanvas(
                    result: const LayoutResult(
                      schemaVersion: 1,
                      slideWidthPt: 200,
                      slideHeightPt: 200,
                      elements: [
                        PlacedElement(
                          elementId: 'frame-1',
                          kind: 'image_frame',
                          roleId: 'image',
                          displayName: '画像',
                          frame: SlideRect(
                            x: 20,
                            y: 20,
                            width: 160,
                            height: 160,
                          ),
                          contentRect: SlideRect(
                            x: 20,
                            y: 20,
                            width: 160,
                            height: 160,
                          ),
                          text: null,
                          // 実ファイルは不要。errorBuilder で空表示になり、
                          // 差し替え用 DragTarget の有無だけを検証する。
                          assetPath: r'C:\missing\filled.png',
                          fitMode: 'contain',
                          crop: null,
                        ),
                      ],
                      violations: [],
                      skippedElementIds: [],
                      previewMode: 'content',
                    ),
                    onSelectFrame: (_, {part = SelectedPart.frame, additive = false}) {},
                    onDropLibraryImage: (frameId, image) async {
                      droppedFrameId = frameId;
                      droppedImage = image;
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final source = tester.getCenter(find.byKey(const Key('library-source')));
    final target = tester.getCenter(find.byType(SlideCanvas));
    final gesture = await tester.startGesture(source);
    await tester.pump();
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(droppedFrameId, 'frame-1');
    expect(droppedImage?.id, 'lib-2');
  });
}
