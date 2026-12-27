import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/library_storage.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';

AppState _state({int count = 6}) {
  final state = AppState();
  state.addLibrarySource(
    LibrarySource(
      id: 's',
      kind: LibrarySourceKind.folder,
      label: 'source',
      origin: r'C:\images',
      groups: [
        LibraryGroup(
          id: 'a',
          label: '上面',
          images: [
            for (var i = 1; i <= count; i++)
              LibraryImage(
                id: 'i$i',
                name: i.isOdd ? 'odd-$i.png' : 'even-$i.png',
                sourceId: 's',
                filePath: 'C:\\images\\$i\\same.png',
                listComment: '上面',
                listIndex: i,
              ),
          ],
        ),
        const LibraryGroup(id: 'b', label: '側面', images: []),
      ],
    ),
  );
  return state;
}

Future<void> _pump(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(1000, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    AppScope(
      state: state,
      service: ReportService(state),
      child: const MaterialApp(
        locale: Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: SourceTray(scope: 'master')),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _click(
  WidgetTester tester,
  int index, {
  bool control = false,
  bool shift = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.tap(find.byKey(Key('master-filename:i$index')));
  await tester.pump();
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  testWidgets('click, control, shift, select all and escape select images only', (
    tester,
  ) async {
    final state = _state();
    await _pump(tester, state);

    expect(find.text('odd-1.png'), findsOneWidget);
    expect(find.text('6枚 · 使用6'), findsOneWidget);
    expect(find.text('0枚 · 使用0'), findsOneWidget);

    await _click(tester, 1);
    await _click(tester, 3, shift: true);
    expect(state.librarySelection.ids, {'i1', 'i2', 'i3'});

    await _click(tester, 2, control: true);
    expect(state.librarySelection.ids, {'i1', 'i3'});

    await _click(tester, 5, control: true);
    expect(state.librarySelection.ids, {'i1', 'i3', 'i5'});

    await _click(tester, 6, control: true, shift: true);
    expect(state.librarySelection.ids, {'i1', 'i3', 'i5', 'i6'});

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(state.librarySelection.length, 6);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(state.librarySelection.length, 0);
    expect(state.includedLibraryImages.length, 6);
    expect(state.selectedFrameId, isNull);
  });

  testWidgets('filtered bulk actions leave hidden selections unchanged', (
    tester,
  ) async {
    final state = _state();
    await _pump(tester, state);
    await _click(tester, 1);
    await _click(tester, 2, control: true);
    await _click(tester, 3, control: true);

    await tester.enterText(find.byKey(const Key('master-search')), 'odd');
    await tester.pump();
    expect(find.byKey(const Key('master-bulk-hidden')), findsOneWidget);
    expect(find.text('3/6枚 · 使用3'), findsOneWidget);

    await tester.tap(find.byKey(const Key('master-bulk-unuse')));
    await tester.pump();
    expect(
      {
        for (final image in state.librarySources.single.groups.first.images)
          if (!image.included) image.id,
      },
      {'i1', 'i3'},
    );

    await _click(tester, 1);
    await _click(tester, 5, shift: true);
    expect(state.librarySelection.ids, {'i1', 'i3', 'i5'});

    await tester.tap(find.byKey(const Key('master-bulk-move')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('側面').last);
    await tester.pumpAndSettle();

    final groups = state.librarySources.single.groups;
    expect(groups.first.images.map((image) => image.id), ['i2', 'i4', 'i6']);
    expect(groups.last.images.map((image) => image.id), ['i1', 'i3', 'i5']);
    expect(groups.last.images.first.included, isFalse);
  });

  testWidgets('selected images move into a new group in one change', (
    tester,
  ) async {
    final state = _state();
    await _pump(tester, state);
    var changes = 0;
    state.onLibraryChanged = (_) => changes++;

    await _click(tester, 4);
    await _click(tester, 2, control: true);
    await tester.tap(find.byKey(const Key('master-bulk-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('bulk-move-text')), '検査');
    await tester.pump();
    await tester.tap(find.byKey(const Key('bulk-move-create')));
    await tester.pumpAndSettle();

    final group = state.librarySources.single.groups.singleWhere(
      (group) => group.label == '検査',
    );
    expect(group.images.map((image) => image.id), ['i2', 'i4']);
    expect(changes, 1);
  });

  testWidgets('bulk actions fit in a narrow image source panel', (
    tester,
  ) async {
    final state = _state();
    tester.view.physicalSize = const Size(800, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AppScope(
        state: state,
        service: ReportService(state),
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 220,
                height: 700,
                child: SourceTray(scope: 'master'),
              ),
            ),
          ),
        ),
      ),
    );
    await _click(tester, 1);
    final second = find.byKey(const Key('master-filename:i2'), skipOffstage: false);
    await tester.ensureVisible(second);
    await tester.pump();
    await _click(tester, 2, shift: true);
    expect(find.byKey(const Key('master-bulk-bar')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byKey(const Key('master-search')), 'odd');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    // 検索欄の Ctrl+A は文字列の選択に使い、画像の選択を変えない。
    expect(state.librarySelection.ids, {'i1', 'i2'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging a selected image moves the whole selection', (
    tester,
  ) async {
    final state = _state();
    await _pump(tester, state);
    await _click(tester, 1);
    await _click(tester, 3, shift: true);

    final start = tester.getCenter(find.byKey(const Key('master-filename:i2')));
    final end = tester.getCenter(find.byKey(const Key('master-drop:b')));
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(20, 20));
    await tester.pump();
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      state.librarySources.single.groups.last.images.map((image) => image.id),
      ['i1', 'i2', 'i3'],
    );
  });

  test('stored library keeps unused images, empty groups and order', () {
    final state = _state();
    state.setLibraryImageIdsIncluded({'i2'}, included: false);
    final source = state.librarySources.single;
    final reversed = LibrarySource(
      id: source.id,
      kind: source.kind,
      label: source.label,
      origin: source.origin,
      groups: source.groups.reversed.toList(),
    );
    final restored = decodeLibrary(encodeLibrary([reversed]), r'C:\project');
    expect(restored.single.groups.map((group) => group.id), ['b', 'a']);
    final images = restored.single.groups.last.images;
    expect(images[1].included, isFalse);
    expect(images[0].filePath, isNot(images[1].filePath));
  });

  test('moving across sources uses each source and keeps image identity', () {
    final state = _state();
    state.addLibrarySource(
      const LibrarySource(
        id: 't',
        kind: LibrarySourceKind.files,
        label: 'other',
        origin: '',
        groups: [
          LibraryGroup(
            id: 'ta',
            label: '上面',
            images: [
              LibraryImage(
                id: 't1',
                name: 'odd-1.png',
                sourceId: 't',
                filePath: r'D:\other\odd-1.png',
              ),
            ],
          ),
        ],
      ),
    );
    expect(
      state.moveLibraryImages(
        imageIds: {'i1', 't1'},
        sourceId: 's',
        groupId: 'b',
        categoryName: '側面',
      ),
      isNull,
    );
    expect(state.librarySources[0].groups[1].images.single.id, 'i1');
    expect(state.librarySources[1].groups.last.label, '側面');
    expect(state.librarySources[1].groups.last.images.single.id, 't1');

    final before = state.librarySources;
    expect(
      state.moveLibraryImages(imageIds: {'i2', 't1'}, newGroup: '上面'),
      isNotNull,
    );
    expect(state.librarySources, before);
  });

  testWidgets('2000 images can be selected and moved together', (tester) async {
    final state = _state(count: 2000);
    await _pump(tester, state);
    await _click(tester, 1);
    final watch = Stopwatch()..start();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    watch.stop();
    expect(state.librarySelection.length, 2000);
    expect(find.byType(Checkbox).evaluate().length, lessThan(200));

    final move = Stopwatch()..start();
    state.moveLibraryImages(
      imageIds: state.librarySelection.ids,
      sourceId: 's',
      groupId: 'b',
    );
    await tester.pump();
    move.stop();
    expect(state.librarySources.single.groups.last.images.length, 2000);
    // ignore: avoid_print
    print(
      '2000 images: select ${watch.elapsedMilliseconds} ms, '
      'move ${move.elapsedMilliseconds} ms',
    );
  });
}
