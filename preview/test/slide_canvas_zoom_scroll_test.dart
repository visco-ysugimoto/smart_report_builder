import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';

void main() {
  testWidgets('zoomed canvas scrollbars move content via scroll controllers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 320);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 320,
            child: SlideCanvas(
              result: const LayoutResult(
                schemaVersion: 1,
                slideWidthPt: 720,
                slideHeightPt: 540,
                elements: [
                  PlacedElement(
                    elementId: 'frame-1',
                    kind: 'image_frame',
                    roleId: 'image',
                    displayName: '画像',
                    frame: SlideRect(x: 40, y: 40, width: 200, height: 150),
                    contentRect: SlideRect(x: 40, y: 40, width: 200, height: 150),
                    text: null,
                    assetPath: null,
                    fitMode: 'contain',
                    crop: null,
                  ),
                ],
                violations: [],
                skippedElementIds: [],
                previewMode: 'content',
              ),
              onSelectFrame: (_, {part = SelectedPart.frame, additive = false}) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 125%×3 ≈ 195% まで拡大し、縦横ともビューポートを超えるようにする。
    await tester.tap(find.byKey(const Key('canvas-zoom-in')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('canvas-zoom-in')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('canvas-zoom-in')));
    await tester.pumpAndSettle();
    expect(find.text('195%'), findsOneWidget);

    final vertical = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    );
    final horizontal = find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.right,
    );
    expect(vertical, findsOneWidget);
    expect(horizontal, findsOneWidget);

    final vState = tester.state<ScrollableState>(vertical);
    final hState = tester.state<ScrollableState>(horizontal);
    expect(vState.position.maxScrollExtent, greaterThan(0));
    expect(hState.position.maxScrollExtent, greaterThan(0));

    final vTarget = vState.position.maxScrollExtent.clamp(20.0, 80.0);
    final hTarget = hState.position.maxScrollExtent.clamp(20.0, 80.0);
    vState.position.jumpTo(vTarget);
    hState.position.jumpTo(hTarget);
    await tester.pumpAndSettle();

    expect(vState.position.pixels, greaterThan(0));
    expect(hState.position.pixels, greaterThan(0));
  });
}
