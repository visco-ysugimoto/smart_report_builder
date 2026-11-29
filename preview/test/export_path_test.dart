import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/screens/expand_screen.dart';

void main() {
  test('export starts in the evaluation folder', () async {
    final root = await Directory.systemTemp.createTemp('export_path_');
    addTearDown(() => root.delete(recursive: true));
    final evaluation = Directory('${root.path}\\084316_会社_案件\\評価');
    final workspace = Directory('${root.path}\\workspace');
    await evaluation.create(recursive: true);
    await workspace.create();
    final report = File('${evaluation.path}\\084316_report.pptx');
    await report.writeAsString('pptx');

    expect(
      defaultExportPath(
        evaluationReport: report.path,
        evaluationDirectory: evaluation.path,
        projectDirectory: workspace.path,
      ),
      report.path,
    );
  });

  test('export falls back to the workspace when the evaluation folder is gone', () async {
    final root = await Directory.systemTemp.createTemp('export_path_');
    addTearDown(() => root.delete(recursive: true));
    final workspace = Directory('${root.path}\\workspace');
    await workspace.create();

    expect(
      defaultExportPath(
        evaluationDirectory: '${root.path}\\missing',
        projectDirectory: workspace.path,
      ),
      '${workspace.path}${Platform.pathSeparator}report_export.pptx',
    );
  });
}
