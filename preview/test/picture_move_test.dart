import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';

void main() {
  testWidgets('dragging saves the visible image position and keeps its size', (
    tester,
  ) async {
    final saved = <List<double>>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SlideCanvas(
            result: const LayoutResult(
              schemaVersion: 1,
              slideWidthPt: 400,
              slideHeightPt: 200,
              elements: [
                PlacedElement(
                  elementId: 'frame-1',
                  kind: 'image_frame',
                  roleId: 'image',
                  displayName: '画像',
                  frame: SlideRect(x: 0, y: 20, width: 400, height: 160),
                  contentRect: SlideRect(x: 120, y: 20, width: 160, height: 160),
                  groupFrame: SlideRect(x: 0, y: 0, width: 400, height: 200),
                  text: null,
                  assetPath: r'C:\missing\filled.png',
                  fitMode: 'contain',
                  crop: null,
                ),
              ],
              violations: [],
              skippedElementIds: [],
              previewMode: 'content',
            ),
            onResizeFrame: (id, x, y, width, height) async {
              expect(id, 'frame-1');
              saved.add([x, y, width, height]);
            },
          ),
        ),
      ),
    );
    await tester.pump();

    final image = find.byType(Image);
    expect(image, findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(image));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-2000, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(saved, hasLength(1));
    expect(saved.single[0], closeTo(0, 0.001));
    expect(saved.single[1], closeTo(0.1, 0.001));
    expect(saved.single[2], closeTo(0.4, 0.001));
    expect(saved.single[3], closeTo(0.8, 0.001));
  });
}
