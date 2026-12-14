import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';

Future<String> _writeZip(Directory root, List<ArchiveFile> files) async {
  final archive = Archive();
  for (final file in files) {
    archive.addFile(file);
  }
  final path = '${root.path}/task.zip';
  await File(path).writeAsBytes(ZipEncoder().encode(archive)!);
  return path;
}

void main() {
  test('full-width digits still find the numbered VTV folders', () async {
    final root = await Directory.systemTemp.createTemp('vtv-width-');
    addTearDown(() => root.delete(recursive: true));
    await Directory(
      '${root.path}${Platform.pathSeparator}g01${Platform.pathSeparator}03${Platform.pathSeparator}img',
    ).create(recursive: true);

    final located = findVtvTaskImageDirectory(
      root.path,
      groupNumber: '１',
      taskNumber: '３',
    );
    expect(located, isNotNull);
    expect(taskNumberFieldText('ｇ０１あ'), '01');
    expect(taskNumberFieldText('３'), '3');
  });

  test('BMP-only task zip without reference txt imports', () async {
    final root = await Directory.systemTemp.createTemp('task-zip-bmp-');
    addTearDown(() => root.delete(recursive: true));
    final zip = await _writeZip(root, [
      ArchiveFile('viscotech/task/g01/01/img/b.bmp', 4, [0, 0, 0, 0]),
      ArchiveFile('viscotech/task/g01/01/img/a.bmp', 4, [1, 1, 1, 1]),
    ]);
    final source = await loadTaskFileImages(
      sourceId: 'zip-bmp-only',
      filePath: zip,
      groupNumber: '1',
      taskNumber: '1',
    );
    expect(source.imageCount, 2);
    expect(
      source.groups.single.images.map((image) => image.name).toList(),
      ['a.bmp', 'b.bmp'],
    );
  });

  test('task zip with reference txt follows FILE order', () async {
    final root = await Directory.systemTemp.createTemp('task-zip-txt-');
    addTearDown(() => root.delete(recursive: true));
    const listText = 'FILE=b.bmp\nFILE=a.bmp';
    final zip = await _writeZip(root, [
      ArchiveFile('viscotech/task/g01/01/img/a.bmp', 4, [0, 0, 0, 0]),
      ArchiveFile('viscotech/task/g01/01/img/b.bmp', 4, [1, 1, 1, 1]),
      ArchiveFile(
        'viscotech/task/g01/01/img/list.txt',
        listText.length,
        utf8.encode(listText),
      ),
    ]);
    final source = await loadTaskFileImages(
      sourceId: 'zip-with-txt',
      filePath: zip,
      groupNumber: '1',
      taskNumber: '1',
    );
    expect(
      source.groups.single.images.map((image) => image.name).toList(),
      ['b.bmp', 'a.bmp'],
    );
  });

  test('arrangeImageGroups ignores empty reference lists', () {
    final groups = arrangeImageGroups(
      baseLabel: 'g01/01',
      names: [
        r'viscotech/task/g01/01/img/z.bmp',
        r'viscotech/task/g01/01/img/a.bmp',
      ],
      references: const [
        TaskReference(listName: 'empty.txt', refs: []),
      ],
    );
    expect(groups.length, 1);
    expect(groups.single.names, [
      r'viscotech/task/g01/01/img/a.bmp',
      r'viscotech/task/g01/01/img/z.bmp',
    ]);
  });
}