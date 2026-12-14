import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';

class _Service extends Fake implements ReportService {
  @override
  dynamic noSuchMethod(Invocation call) => Future<void>.value();
}

const _project = '''
{"slides":[{"id":"s1","slide":{"title":"t","bindings":[
  {"elementId":"frame-1","assetId":"a1"},
  {"elementId":"text-caption","text":"見解"}
]}}],"assets":[{"id":"a1","verdict":""}]}
''';

LayoutResult _layout() {
  return const LayoutResult(
    schemaVersion: 1,
    slideWidthPt: 400,
    slideHeightPt: 300,
    elements: [
      PlacedElement(
        elementId: 'frame-1',
        kind: 'image_frame',
        roleId: 'image',
        displayName: '全体画像',
        frame: SlideRect(x: 10, y: 10, width: 180, height: 120),
        contentRect: SlideRect(x: 10, y: 10, width: 180, height: 120),
        text: '見出し',
        assetPath: r'C:\img\sample.bmp',
        fitMode: 'contain',
        crop: null,
        groupFrame: SlideRect(x: 0, y: 0, width: 200, height: 160),
        textAnchor: 'above',
        fontPt: 14,
      ),
      PlacedElement(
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
    ],
    violations: [],
    skippedElementIds: [],
    previewMode: 'content',
  );
}

Widget _host({
  required double height,
  required Widget child,
  required AppState state,
}) {
  return AppScope(
    state: state,
    service: _Service(),
    child: MaterialApp(
      locale: const Locale('ja'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SizedBox(width: 360, height: height, child: child),
      ),
    ),
  );
}

AppState _state() {
  final state = AppState();
  state.updateDocuments(layout: _layout(), projectJson: _project);
  state.selectSlide('s1');
  state.selectFrame('frame-1');
  return state;
}

void main() {
  testWidgets('画像を選ぶと画像の設定だけが出て説明文は出ない', (tester) async {
    tester.view.physicalSize = const Size(800, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(height: 700, child: const FindingEditor(), state: _state()),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('frame-role-dropdown')), findsOneWidget);
    expect(find.byKey(const Key('frame-heading:frame-1:見出し')), findsOneWidget);
    expect(
      find.byKey(const Key('frame-heading-place:frame-1:above')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('caption-size:12')), findsNothing);
    expect(find.text('説明文のサイズ'), findsNothing);
    final fit = tester.getSize(find.byKey(const Key('frame-fit:frame-1')));
    final smaller = tester.getSize(
      find.byKey(const Key('frame-smaller:frame-1')),
    );
    final larger = tester.getSize(
      find.byKey(const Key('frame-larger:frame-1')),
    );
    expect(fit.width, closeTo(smaller.width, 1));
    expect(fit.width, closeTo(larger.width, 1));
    expect(fit.height, closeTo(smaller.height, 1));
    final none = tester.getSize(find.byKey(const Key('image-verdict:none')));
    final hold = tester.getSize(find.byKey(const Key('image-verdict:hold')));
    expect(none.width, closeTo(hold.width, 1));
  });

  testWidgets('見出しを選ぶと見出しの設定だけが出る', (tester) async {
    tester.view.physicalSize = const Size(800, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = _state();
    state.selectFrame('frame-1', part: SelectedPart.heading);
    await tester.pumpWidget(
      _host(height: 700, child: const FindingEditor(), state: state),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('frame-heading:frame-1:見出し')), findsOneWidget);
    expect(find.byKey(const Key('frame-role-dropdown')), findsNothing);
    expect(find.byKey(const Key('caption-size:12')), findsNothing);
  });

  testWidgets('テキストを選ぶと右側に文字設定が出る', (tester) async {
    tester.view.physicalSize = const Size(800, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = _state();
    state.selectFrame('note-1');
    await tester.pumpWidget(
      _host(height: 700, child: const FindingEditor(), state: state),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('free-text:note-1:メモ')), findsOneWidget);
    expect(find.byKey(const Key('caption-size:12')), findsNothing);
    expect(find.byKey(const Key('frame-role-dropdown')), findsNothing);
  });

  testWidgets('部品を選んでいないときは説明文の設定が出る', (tester) async {
    tester.view.physicalSize = const Size(800, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = _state();
    state.selectFrame(null);
    await tester.pumpWidget(
      _host(height: 700, child: const FindingEditor(), state: state),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('caption-size:12')), findsOneWidget);
    expect(find.byKey(const Key('finding-title')), findsOneWidget);
    expect(find.byKey(const Key('frame-role-dropdown')), findsNothing);
    final sizeBox = tester.getSize(find.byKey(const Key('caption-size:12')));
    final borderBox = tester.getSize(
      find.byKey(const Key('caption-border:none')),
    );
    expect(sizeBox.height, closeTo(borderBox.height, 1));
  });

  testWidgets('画像を選んだ右ペインは狭い高さでも溢れない', (tester) async {
    tester.view.physicalSize = const Size(800, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _host(height: 560, child: const FindingEditor(), state: _state()),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final host = tester.getRect(find.byType(FindingEditor));
    final rect = tester.getRect(find.byKey(const Key('frame-role-dropdown')));
    expect(rect.bottom, lessThanOrEqualTo(host.bottom + 1));
    expect(rect.top, greaterThanOrEqualTo(host.top));
    expect(find.byKey(const Key('caption-size:12')), findsNothing);
  });

  testWidgets('展開の右ペインも画像設定で溢れない', (tester) async {
    tester.view.physicalSize = const Size(800, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = _state();
    state.setStep(WorkflowStep.expand);
    await tester.pumpWidget(
      _host(height: 640, child: const SlideInspector(), state: state),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('frame-role-dropdown')), findsOneWidget);
    expect(find.byKey(const Key('inspector-title')), findsNothing);
    expect(find.byKey(const Key('inspector-finding')), findsNothing);
  });
}
