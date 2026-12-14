import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const frame = PlacedElement(
    elementId: 'frame-1',
    kind: 'image_frame',
    roleId: 'image',
    displayName: '画像1',
    frame: SlideRect(x: 0, y: 0, width: 100, height: 100),
    contentRect: null,
    text: null,
    assetPath: null,
    fitMode: 'contain',
    crop: null,
  );

  testWidgets('shows split and merge buttons for a contain frame', (
    tester,
  ) async {
    String? splitArrangement;
    String? mergeId;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: FramePropertyPanel(
              frame: frame,
              sourceFrames: const [],
              linkedRoi: null,
              imageControls: true,
              headings: false,
              onRoleChange: null,
              onZoomSource: null,
              onZoomColor: null,
              onHeading: null,
              onHeadingPlace: null,
              onHeadingSize: null,
              onResizeFrame: null,
              onSplitFrame: (id, arrangement) async {
                splitArrangement = arrangement;
              },
              onMergeFrames: (id) async {
                mergeId = id;
              },
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('frame-split-left-right:frame-1')), findsOneWidget);
    expect(find.byKey(const Key('frame-split-top-bottom:frame-1')), findsOneWidget);
    expect(find.byKey(const Key('frame-merge:frame-1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('frame-split-left-right:frame-1')));
    await tester.pump();
    expect(splitArrangement, 'left-right');

    await tester.tap(find.byKey(const Key('frame-split-top-bottom:frame-1')));
    await tester.pump();
    expect(splitArrangement, 'top-bottom');

    await tester.tap(find.byKey(const Key('frame-merge:frame-1')));
    await tester.pump();
    expect(mergeId, 'frame-1');
  });

  testWidgets('hides split and merge buttons for a zoom frame', (tester) async {
    const zoom = PlacedElement(
      elementId: 'frame-zoom',
      kind: 'image_frame',
      roleId: 'zoom',
      displayName: '拡大画像',
      frame: SlideRect(x: 0, y: 0, width: 100, height: 100),
      contentRect: null,
      text: null,
      assetPath: null,
      fitMode: 'roi',
      crop: null,
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: FramePropertyPanel(
            frame: zoom,
            sourceFrames: const [],
            linkedRoi: null,
            imageControls: true,
            headings: false,
            onRoleChange: null,
            onZoomSource: null,
            onZoomColor: null,
            onHeading: null,
            onHeadingPlace: null,
            onHeadingSize: null,
            onResizeFrame: null,
            onSplitFrame: (id, arrangement) async {},
            onMergeFrames: (id) async {},
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('frame-split-left-right:frame-zoom')), findsNothing);
    expect(find.byKey(const Key('frame-merge:frame-zoom')), findsNothing);
  });
}
