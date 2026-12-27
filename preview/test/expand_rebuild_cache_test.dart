import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/rebuild_cache.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';

Widget localized(Widget child, {ThemeData? theme}) => MaterialApp(
  locale: const Locale('ja'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: theme,
  themeAnimationDuration: Duration.zero,
  home: Scaffold(body: child),
);

LibrarySource source(int count, {String prefix = 'photo'}) => LibrarySource(
  id: 'src',
  kind: LibrarySourceKind.files,
  label: 'files',
  origin: 'files',
  groups: [
    LibraryGroup(
      id: 'g',
      label: '全体',
      images: [
        for (var i = 0; i < count; i++)
          LibraryImage(id: '$i', name: '$prefix-$i.png', sourceId: 'src'),
      ],
    ),
  ],
);

LayoutResult layout(String title) => LayoutResult(
  schemaVersion: 1,
  slideWidthPt: 720,
  slideHeightPt: 540,
  elements: const [
    PlacedElement(
      elementId: 'frame-1',
      kind: 'image_frame',
      roleId: 'image',
      displayName: '画像',
      frame: SlideRect(x: 40, y: 140, width: 200, height: 150),
      contentRect: SlideRect(x: 40, y: 140, width: 200, height: 150),
      text: null,
      assetPath: null,
      fitMode: 'contain',
      crop: null,
    ),
  ],
  violations: const [],
  skippedElementIds: const [],
  previewMode: 'content',
  titleText: title,
  titleFrame: const SlideRect(x: 40, y: 20, width: 600, height: 60),
);

void main() {
  void setSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('cached widgets call the latest action and follow theme changes', (
    tester,
  ) async {
    var builds = 0;
    final calls = <String>[];
    Widget app(String action, String label, Color color) => localized(
      RebuildCache<String>(
        value: action,
        dependencies: [label],
        builder: (context, latest) {
          builds++;
          return TextButton(
            onPressed: () => calls.add(latest.value),
            child: Text(
              label,
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          );
        },
      ),
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: color)),
    );

    await tester.pumpWidget(app('first', 'A', Colors.blue));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app('second', 'A', Colors.blue));
    await tester.pumpAndSettle();
    expect(builds, 1);
    await tester.tap(find.text('A'));
    expect(calls, ['second']);

    await tester.pumpWidget(app('second', 'A', Colors.red));
    await tester.pumpAndSettle();
    expect(builds, 2);
    expect(
      tester.widget<Text>(find.text('A')).style!.color,
      ColorScheme.fromSeed(seedColor: Colors.red).primary,
    );

    await tester.pumpWidget(app('second', 'B', Colors.red));
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
    expect(builds, 3);
  });

  testWidgets('ordinal selector builds only visible choices and selects the last', (
    tester,
  ) async {
    setSize(tester);
    final state = AppState();
    state.addLibrarySource(source(400));
    await tester.pumpWidget(
      AppScope(
        state: state,
        service: ReportService(state),
        child: localized(const SourceTray(scope: 'expand')),
      ),
    );
    final selector = find.byKey(const Key('expand-ordinal'));
    expect(find.text('2枚目'), findsNothing);

    await tester.tap(selector);
    await tester.pumpAndSettle();
    final choices = find.byWidgetPredicate(
      (w) => w is Text && RegExp(r'^\d+枚目$').hasMatch(w.data ?? ''),
    );
    expect(choices.evaluate().length, lessThan(30));

    final menu = find.byWidgetPredicate(
      (w) => w is ListView && w.itemExtent == 48,
    );
    final controller = tester.widget<ListView>(menu).controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.text('400枚目'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: selector, matching: find.text('400枚目')),
      findsOneWidget,
    );

    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.text('400枚目').hitTestable(), findsWidgets);
    await tester.tapAt(const Offset(990, 890));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('expand-ordinal-only')));
    await tester.pump();
    expect(state.includedLibraryImages.map((e) => e.id), ['399']);
  });

  testWidgets('retained image tray shows latest images and keeps its search', (
    tester,
  ) async {
    setSize(tester);
    final state = AppState();
    state.addLibrarySource(source(3));
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      AppScope(
        state: state,
        service: ReportService(state),
        child: localized(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            child: const SourceTray(scope: 'expand'),
            builder: (context, value, child) =>
                TickerMode(enabled: value, child: child!),
          ),
        ),
      ),
    );

    final first = find.byKey(const Key('expand:0'));
    await tester.tap(find.descendant(of: first, matching: find.byType(Checkbox)));
    await tester.pump();
    expect(
      tester.widget<Checkbox>(
        find.descendant(of: first, matching: find.byType(Checkbox)),
      ).value,
      isFalse,
    );

    await tester.enterText(find.byKey(const Key('expand-search')), 'photo-1');
    await tester.pump();
    expect(find.byKey(const Key('expand:0')), findsNothing);
    expect(find.byKey(const Key('expand:1')), findsOneWidget);

    visible.value = false;
    await tester.pump();
    state.addLibrarySource(source(3, prefix: 'photo-1-new'));
    await tester.pump();

    visible.value = true;
    await tester.pump();
    expect(find.byKey(const Key('expand:0')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('expand:0')),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Tooltip &&
              (w.message ?? '').split('\n').first == 'photo-1-new-0.png',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('expand:0')),
        matching: find.text('photo-1-new-0.png'),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(find.byKey(const Key('expand-search'))).controller!.text,
      'photo-1',
    );
  });

  testWidgets('canvas updates after being hidden and uses latest selection handler', (
    tester,
  ) async {
    setSize(tester);
    final calls = <String>[];
    Widget app(LayoutResult result, bool visible, String handler, {String? selected}) =>
        localized(
          TickerMode(
            enabled: visible,
            child: SlideCanvas(
              result: result,
              selectedFrameId: selected,
              onSelectFrame: (id, {part = SelectedPart.frame, additive = false}) {
                calls.add('$handler:$id');
              },
            ),
          ),
        );

    final first = layout('最初');
    await tester.pumpWidget(app(first, true, 'first'));
    await tester.pump();
    await tester.tap(find.text('画像'));
    await tester.pump();

    await tester.pumpWidget(app(first, true, 'second'));
    await tester.pump();
    await tester.tap(find.text('画像'));
    await tester.pump();
    expect(calls, ['first:frame-1', 'second:frame-1']);

    await tester.pumpWidget(app(first, false, 'second'));
    final second = layout('更新後');
    await tester.pumpWidget(app(second, false, 'third'));
    await tester.pump();
    await tester.pumpWidget(app(second, true, 'third', selected: 'frame-1'));
    await tester.pump();
    expect(find.text('更新後'), findsOneWidget);
    expect(find.text('最初'), findsNothing);
    await tester.tap(find.text('画像'));
    await tester.pump();
    expect(calls.last, 'third:frame-1');

    await tester.pumpWidget(app(first, true, 'third'));
    await tester.pump();
    expect(find.text('最初'), findsOneWidget);
  });
}
