import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/roi_persist.dart';

void main() {
  late Directory temp;
  final sep = Platform.pathSeparator;

  String at(String root, List<String> parts) => [root, ...parts].join(sep);

  String file(String root, List<String> parts) {
    final f = File(at(root, parts));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync('');
    return f.path;
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('python-lookup-');
  });

  tearDown(() {
    temp.deleteSync(recursive: true);
  });

  test('directly launched Flutter builds find the repository virtual environment', () {
    final repo = at(temp.path, ['repo']);
    final python = file(repo, ['.venv', 'Scripts', 'python.exe']);
    Directory(at(repo, ['src', 'smart_report_builder'])).createSync(recursive: true);
    final layout = at(temp.path, ['cases', 'case', 'layout.json']);

    for (final mode in ['Debug', 'Profile', 'Release']) {
      final exe = file(repo, [
        'preview', 'build', 'windows', 'x64', 'runner', mode,
        'smart_report_preview.exe',
      ]);
      expect(
        findPythonExecutable(
          layout,
          currentDirectory: File(exe).parent,
          executablePath: exe,
        ),
        python,
      );
      expect(
        findPythonExecutable(
          layout,
          currentDirectory: temp,
          executablePath: exe,
        ),
        python,
      );
    }
  });

  test('distribution and development launches keep their existing environments', () {
    final repo = at(temp.path, ['repo']);
    final development = file(repo, ['.venv', 'Scripts', 'python.exe']);
    final distribution = at(temp.path, ['dist', 'SmartReportBuilder']);
    final bundled = file(distribution, ['.venv', 'Scripts', 'python.exe']);
    final exe = file(distribution, ['app', 'smart_report_preview.exe']);
    final layout = at(temp.path, ['cases', 'case', 'layout.json']);

    expect(
      findPythonExecutable(
        layout,
        currentDirectory: File(exe).parent,
        executablePath: exe,
      ),
      bundled,
    );
    final debug = file(repo, [
      'preview', 'build', 'windows', 'x64', 'runner', 'Debug',
      'smart_report_preview.exe',
    ]);
    expect(
      findPythonExecutable(
        layout,
        currentDirectory: Directory(at(repo, ['preview'])),
        executablePath: debug,
      ),
      development,
    );
  });

  test('returns null when no virtual environment exists', () {
    final repo = at(temp.path, ['repo']);
    Directory(at(repo, ['src', 'smart_report_builder'])).createSync(recursive: true);
    final exe = file(repo, [
      'preview', 'build', 'windows', 'x64', 'runner', 'Debug',
      'smart_report_preview.exe',
    ]);
    expect(
      findPythonExecutable(
        at(temp.path, ['cases', 'case', 'layout.json']),
        currentDirectory: File(exe).parent,
        executablePath: exe,
      ),
      isNull,
    );
  });
}
