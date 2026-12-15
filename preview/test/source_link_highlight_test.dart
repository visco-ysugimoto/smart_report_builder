import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';

class _Service extends Fake implements ReportService {
  @override
  dynamic noSuchMethod(Invocation call) => Future<void>.value();
}

LibrarySource _sourceWithImages(int count) {
  return LibrarySource(
    id: 'src-1',
    kind: LibrarySourceKind.files,
    label: 'VTV',
    origin: r'C:\viscotech\task',
    groups: [
      LibraryGroup(
        id: 'g',
        label: '全体',
        images: [
          for (var i = 1; i <= count; i++)
            LibraryImage(
              id: 'img-$i',
              name: 'photo-$i.png',
              sourceId: 'src-1',
              assetId: 'asset-$i',
              filePath: r'C:\viscotech\task\photo-' '$i.png',
            ),
        ],
      ),
    ],
  );
}

String _projectJson({required String frameId, required String assetId}) =>
    '''
{
  "slides": [
    {
      "id": "slide-1",
      "slide": {
        "title": "t",
        "bindings": [
          {"elementId": "$frameId", "assetId": "$assetId"}
        ]
      }
    }
  ],
  "assets": [
    {"id": "$assetId", "path": "C:/viscotech/task/photo-12.png", "fileName": "photo-12.png"}
  ]
}
''';

void main() {
  test('bound frame resolves to the matching library image id', () {
    final sources = [_sourceWithImages(3)];
    expect(
      libraryImageIdForBoundFrame(
        frameId: 'frame-1',
        projectJson: _projectJson(frameId: 'frame-1', assetId: 'asset-2'),
        projectDirectory: r'C:\work',
        preferredSlideId: 'slide-1',
        sources: sources,
      ),
      'img-2',
    );
    expect(
      libraryImageIdForBoundFrame(
        frameId: 'frame-empty',
        projectJson: _projectJson(frameId: 'frame-1', assetId: 'asset-2'),
        projectDirectory: r'C:\work',
        preferredSlideId: 'slide-1',
        sources: sources,
      ),
      isNull,
    );
  });

  testWidgets('selecting a bound frame scrolls and highlights the source image', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final state = AppState();
    state.setProject(
      directory: r'C:\work',
      projectPath: r'C:\work\project.json',
      layoutPath: r'C:\work\layout.json',
      pptxPath: r'C:\work\out.pptx',
    );
    state.updateDocuments(
      projectJson: _projectJson(frameId: 'frame-1', assetId: 'asset-12'),
    );
    state.selectSlide('slide-1');
    state.addLibrarySource(_sourceWithImages(20));

    await tester.pumpWidget(
      AppScope(
        state: state,
        service: _Service(),
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SizedBox(
              width: 280,
              height: 420,
              child: SourceTray(scope: 'master'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final list = tester.widget<CustomScrollView>(
      find.byKey(const Key('master-list')),
    );
    final controller = list.controller!;
    expect(controller.offset, 0);
    expect(
      find.byKey(const Key('master-linked:img-12'), skipOffstage: false),
      findsNothing,
    );

    state.selectFrame('frame-1');
    await tester.pump();
    await tester.pumpAndSettle();

    expect(controller.offset, greaterThan(0));
    expect(
      find.byKey(const Key('master-linked:img-12'), skipOffstage: false),
      findsOneWidget,
    );

    state.selectFrame('frame-empty');
    await tester.pump();
    expect(
      find.byKey(const Key('master-linked:img-12'), skipOffstage: false),
      findsNothing,
    );
  });
}
