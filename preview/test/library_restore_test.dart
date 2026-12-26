import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/screens/expand_screen.dart';
import 'package:smart_report_preview/screens/master_slide_screen.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';

void main() {
  test('reimporting an archive entry reuses its managed file', () async {
    final root = await Directory.systemTemp.createTemp('zip-import-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/task.zip');
    final assets = Directory('${root.path}/managed');
    const entry = 'task/image.bmp';
    Future<String> importEntry(List<int> bytes) async {
      final archive = Archive()
        ..addFile(ArchiveFile(entry, bytes.length, bytes));
      await file.writeAsBytes(ZipEncoder().encode(archive));
      return materializeZipImage(assets, readZipCatalog(file.path), entry);
    }

    final original = await importEntry([1, 2, 3]);
    expect(await importEntry([1, 2, 3]), original);
    final revision = await importEntry([1, 2, 4]);
    expect(revision, isNot(original));
    await file.delete();
    expect(await File(original).readAsBytes(), [1, 2, 3]);
    expect(await File(revision).readAsBytes(), [1, 2, 4]);
  });

  test('registered assets become the image list', () {
    final source = librarySourceFromProject(
      projectJson: '''
      {
        "assets": [
          {
            "path": "images/b.png",
            "fileName": "b.png",
            "listIndex": 2,
            "listComment": "拡大"
          },
          {
            "path": "C:/vtv/a.png",
            "fileName": "a.png",
            "listIndex": 1,
            "listComment": "全体"
          }
        ]
      }
      ''',
      projectDirectory: r'C:\work\report',
    );

    expect(source, isNotNull);
    expect(source!.imageCount, 2);
    expect(source.groups.map((group) => group.label), ['全体', '拡大']);
    expect(source.groups.first.images.single.filePath, r'C:\vtv\a.png');
    expect(
      source.groups.last.images.single.filePath,
      r'C:\work\report\images\b.png',
    );
  });

  testWidgets(
    'the image list is still there after returning to the first slide',
    (tester) async {
      tester.view.physicalSize = const Size(2400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = AppState();
      state.setStep(WorkflowStep.master);
      state.addLibrarySource(
        LibrarySource(
          id: 'src-1',
          kind: LibrarySourceKind.files,
          label: 'VTV',
          origin: r'C:\viscotech\task',
          groups: const [
            LibraryGroup(
              id: 'g',
              label: '全体',
              images: [
                LibraryImage(
                  id: 'img-1',
                  name: 'photo.png',
                  sourceId: 'src-1',
                  filePath: r'C:\viscotech\task\photo.png',
                ),
              ],
            ),
          ],
        ),
      );
      final service = ReportService(state);

      await tester.pumpWidget(
        AppScope(
          state: state,
          service: service,
          child: MaterialApp(
            locale: const Locale('ja'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: _StepHost()),
          ),
        ),
      );

      expect(find.byKey(const Key('master:img-1')), findsOneWidget);

      state.setStep(WorkflowStep.expand);
      await tester.pump();
      expect(find.byKey(const Key('expand:img-1')), findsOneWidget);

      state.setStep(WorkflowStep.master);
      await tester.pump();
      expect(find.byKey(const Key('master:img-1')), findsOneWidget);
      expect(state.totalLibraryImages, 1);
    },
  );

  testWidgets('the nth image of every comment can be used together', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState();
    state.addLibrarySource(
      LibrarySource(
        id: 'vtv',
        kind: LibrarySourceKind.taskFile,
        label: 'VTV',
        origin: 'task.ziq',
        groups: const [
          LibraryGroup(
            id: 'comment-a',
            label: '傷A',
            images: [
              LibraryImage(id: 'a1', name: 'a1.png', sourceId: 'vtv'),
              LibraryImage(id: 'a2', name: 'a2.png', sourceId: 'vtv'),
            ],
          ),
          LibraryGroup(
            id: 'comment-b',
            label: '傷B',
            images: [
              LibraryImage(id: 'b1', name: 'b1.png', sourceId: 'vtv'),
              LibraryImage(id: 'b2', name: 'b2.png', sourceId: 'vtv'),
            ],
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      AppScope(
        state: state,
        service: ReportService(state),
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SourceTray(scope: 'master')),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('master-ordinal')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2枚目').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('master-ordinal-only')));
    await tester.pump();

    expect(state.includedLibraryImages.map((image) => image.id), ['a2', 'b2']);

    await tester.tap(find.byKey(const Key('master-group:vtv:comment-a')));
    await tester.pump();
    expect(state.includedLibraryImages.map((image) => image.id), [
      'a1',
      'a2',
      'b2',
    ]);
  });

  testWidgets('clear tray asks the service to drop placed images', (
    tester,
  ) async {
    final state = AppState();
    state.addLibrarySource(
      LibrarySource(
        id: 'src-1',
        kind: LibrarySourceKind.files,
        label: 'files',
        origin: r'C:\img',
        groups: const [
          LibraryGroup(
            id: 'g',
            label: '全体',
            images: [
              LibraryImage(
                id: 'img-1',
                name: 'photo.png',
                sourceId: 'src-1',
                assetId: 'a1',
                filePath: r'C:\img\photo.png',
              ),
            ],
          ),
        ],
      ),
    );
    final service = _ClearTrayService();
    await tester.pumpWidget(
      AppScope(
        state: state,
        service: service,
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SizedBox(
              width: 280,
              height: 480,
              child: SourceTray(scope: 'master'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('master-clear')));
    await tester.pumpAndSettle();
    expect(service.calls, 0);
    await tester.tap(find.byKey(const Key('tray-remove-cancel')));
    await tester.pumpAndSettle();
    expect(service.calls, 0);
    expect(state.librarySources, isNotEmpty);

    await tester.tap(find.byKey(const Key('master-clear')));
    await tester.pumpAndSettle();
    expect(service.calls, 0);
    await tester.tap(find.byKey(const Key('tray-remove-confirm')));
    await tester.pumpAndSettle();
    expect(service.calls, 1);
    expect(state.librarySources, isNotEmpty);
  });

  testWidgets('the image list can widen into the guide and fill the page', (
    tester,
  ) async {
    traySpan.value = TraySpan.normal;
    addTearDown(() => traySpan.value = TraySpan.normal);
    expect(sourceTrayWidth(compact: false, span: TraySpan.normal), 300);
    expect(sourceTrayWidth(compact: false, span: TraySpan.wide), 564);
    expect(sourceTrayWidth(compact: true, span: TraySpan.wide), 484);

    await tester.pumpWidget(
      AppScope(
        state: AppState(),
        service: _ClearTrayService(),
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SourceTray(scope: 'master')),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('master-widen')));
    await tester.pump();
    expect(traySpan.value, TraySpan.wide);

    await tester.tap(find.byKey(const Key('master-fullscreen')));
    await tester.pump();
    expect(traySpan.value, TraySpan.full);

    await tester.tap(find.byKey(const Key('master-fullscreen')));
    await tester.pump();
    expect(traySpan.value, TraySpan.normal);
  });

  testWidgets('VTV group and task fields keep half-width digits', (
    tester,
  ) async {
    await tester.pumpWidget(
      AppScope(
        state: AppState(),
        service: _ClearTrayService(),
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SourceTray(scope: 'master')),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('tray-add-vtv')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('vtv-group')), '１２');
    await tester.enterText(find.byKey(const Key('vtv-task')), 'あ３');
    await tester.pump();

    expect(
      tester.widget<TextField>(find.byKey(const Key('vtv-group'))).controller?.text,
      '12',
    );
    expect(
      tester.widget<TextField>(find.byKey(const Key('vtv-task'))).controller?.text,
      '3',
    );
  });
}

class _ClearTrayService extends Fake implements ReportService {
  int calls = 0;

  @override
  Future<void> clearTray() async {
    calls += 1;
  }
}

class _StepHost extends StatelessWidget {
  const _StepHost();

  @override
  Widget build(BuildContext context) {
    final step = AppScope.stateOf(context).step;
    return IndexedStack(
      index: step == WorkflowStep.expand ? 1 : 0,
      sizing: StackFit.expand,
      children: const [MasterSlideScreen(), ExpandScreen()],
    );
  }
}
