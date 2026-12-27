import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/roi_persist.dart' show reportSession;
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';

void main() {
  test(
    'bulk edits are undone, saved and restored through the edit session',
    () async {
      final root = await Directory.systemTemp.createTemp('source-bulk-');
      final state = AppState();
      final service = ReportService(state);
      final project = File('${root.path}${Platform.pathSeparator}project.json');
      try {
        final python = File(
          '${Directory.current.parent.path}${Platform.pathSeparator}.venv'
          '${Platform.pathSeparator}Scripts${Platform.pathSeparator}python.exe',
        );
        final created = await Process.run(
          python.existsSync() ? python.path : 'python',
          [
            '-c',
            'import sys; from smart_report_builder.project_factory import create_report; '
                'from smart_report_builder.project_store import save_project; '
                'save_project(create_report(), sys.argv[1])',
            project.path,
          ],
          environment: {
            'PYTHONPATH':
                '${Directory.current.parent.path}${Platform.pathSeparator}src',
          },
        );
        expect(created.exitCode, 0, reason: '${created.stderr}');
        final original = await project.readAsString();
        await service.openProject(project.path);
        expect(await project.readAsString(), original);

        final images = [
          for (var i = 0; i < 2000; i++)
            LibraryImage(
              id: 'i$i',
              name: 'same.png',
              sourceId: 'src-1',
              filePath: '${root.path}${Platform.pathSeparator}$i'
                  '${Platform.pathSeparator}same.png',
              listIndex: i + 1,
            ),
        ];
        state.addLibrarySource(
          LibrarySource(
            id: 'src-1',
            kind: LibrarySourceKind.files,
            label: 'files',
            origin: '',
            groups: [LibraryGroup(id: 'all', label: '全体', images: images)],
          ),
        );
        await service.save();
        expect(state.errorMessage, isNull);

        final selected = {for (var i = 0; i < 1000; i++) 'i$i'};
        final watch = Stopwatch()..start();
        state.moveLibraryImages(imageIds: selected, newGroup: '検査');
        while (!reportSession.dirty && watch.elapsedMilliseconds < 10000) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
        // 保存を挟まず、同期の完了を待つ。
        while (watch.elapsedMilliseconds < 20000) {
          final doc = reportSession.projectDocument;
          final lib = doc?['imageLibrary'];
          if (lib is Map &&
              ((lib['sources'] as List).first['groups'] as List).length == 2) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        watch.stop();
        // ignore: avoid_print
        print('2000 images: sync ${watch.elapsedMilliseconds} ms');

        expect(state.librarySources.single.groups.length, 2);
        await service.undo();
        expect(state.errorMessage, isNull);
        expect(state.librarySources.single.groups.length, 1);
        expect(state.librarySources.single.groups.single.images.length, 2000);

        await service.redo();
        expect(state.librarySources.single.groups.length, 2);

        state.setLibraryImageIdsIncluded(selected, included: false);
        final frame = state.result!.elements.firstWhere(
          (e) => e.kind == 'image_frame',
        );
        await service.setHeading(frameId: frame.elementId, text: '見出し');
        await service.undo();
        expect(
          state.librarySources.single.groups
              .expand((g) => g.images)
              .where((image) => !image.included)
              .length,
          1000,
        );

        await service.save();
        expect(state.errorMessage, isNull);
        final saved = jsonDecode(await project.readAsString()) as Map;
        expect(saved['imageLibrary'], isNotNull);

        state.closeProject();
        await service.openProject(project.path);
        final groups = state.librarySources.single.groups;
        expect(groups.map((g) => g.label), ['全体', '検査']);
        expect(groups.first.images.length, 1000);
        expect(groups.last.images.every((image) => !image.included), isTrue);
        expect(groups.last.images.first.filePath, images.first.filePath);

        expect(await service.removeLibraryImages({'i0', 'i1'}), isTrue);
        expect(state.totalLibraryImages, 1998);
        await service.undo();
        expect(state.totalLibraryImages, 2000);
      } finally {
        reportSession.close();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        try {
          await root.delete(recursive: true);
        } on FileSystemException {
          // 終了待ちのプロセスがファイルを保持している場合がある。
        }
      }
    },
    skip: !Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
