import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_state.dart';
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

  testWidgets('shows split buttons and disables merge for a single frame', (
    tester,
  ) async {
    String? splitArrangement;
    List<String>? mergeIds;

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
              selectedFrameIds: const ['frame-1'],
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
              onMergeFrames: (ids) async {
                mergeIds = ids;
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
    final merge = tester.widget<OutlinedButton>(
      find.byKey(const Key('frame-merge:frame-1')),
    );
    expect(merge.onPressed, isNull);

    await tester.tap(find.byKey(const Key('frame-split-left-right:frame-1')));
    await tester.pump();
    expect(splitArrangement, 'left-right');
    expect(mergeIds, isNull);
  });

  testWidgets('enables merge when multiple frames are selected', (tester) async {
    List<String>? mergeIds;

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
              selectedFrameIds: const ['frame-1', 'frame-2'],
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
              onMergeFrames: (ids) async {
                mergeIds = ids;
              },
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('frame-split-left-right:frame-1')), findsNothing);
    await tester.tap(find.byKey(const Key('frame-merge:frame-1')));
    await tester.pump();
    expect(mergeIds, ['frame-1', 'frame-2']);
  });

  test('AppState selectFrame supports additive multi-select', () {
    final state = AppState();
    state.selectFrame('frame-1');
    expect(state.selectedFrameId, 'frame-1');
    expect(state.selectedFrameIds, ['frame-1']);

    state.selectFrame('frame-2', additive: true);
    expect(state.selectedFrameId, 'frame-2');
    expect(state.selectedFrameIds, ['frame-1', 'frame-2']);

    state.selectFrame('frame-1', additive: true);
    expect(state.selectedFrameId, 'frame-2');
    expect(state.selectedFrameIds, ['frame-2']);

    state.selectFrame(null);
    expect(state.selectedFrameId, isNull);
    expect(state.selectedFrameIds, isEmpty);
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
            selectedFrameIds: const ['frame-zoom'],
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
            onMergeFrames: (ids) async {},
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
