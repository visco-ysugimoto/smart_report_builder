import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show pythonExecutableNearLayout, reportSession;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/cover_form_dialog.dart';

/// 表紙・評価結果と、機器リスト・カメラ視野を評価レポートへ書く。
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  bool _writing = false;
  String? _notice;
  bool _noticeIsError = false;

  Future<void> _writeAndContinue() async {
    final state = AppScope.stateOf(context);
    final evaluation = state.evaluationCase;
    if (evaluation == null || _writing) return;
    final l10n = AppLocalizations.of(context);
    final reportName = await _rename(evaluation, state.paper);
    if (reportName == null || !mounted) return;
    final values = await showCoverFormDialog(
      context,
      request: evaluation.request,
      reportName: reportName,
    );
    if (values == null || !mounted) return;
    setState(() {
      _writing = true;
      _notice = l10n.coverWriting;
      _noticeIsError = false;
    });
    try {
      await _writeCover(evaluation, reportName, values);
      if (!mounted) return;
      setState(() => _notice = l10n.equipmentWriting);
      await _writeEquipment(evaluation, reportName);
      if (!mounted) return;
      state.setEvaluationCase(
        EvaluationCase(
          request: evaluation.request,
          caseDirectory: evaluation.caseDirectory,
          reportDirectory: evaluation.reportDirectory,
          alreadyExisted: evaluation.alreadyExisted,
          reportName: reportName,
        ),
      );
      state.reach(WorkflowStep.camera);
      state.setStep(WorkflowStep.camera);
    } catch (error) {
      if (!mounted) return;
      final message = error is FormatException ? error.message : error.toString();
      setState(() {
        _notice = message;
        _noticeIsError = true;
      });
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  Future<String?> _rename(EvaluationCase evaluation, String paper) async {
    final l10n = AppLocalizations.of(context);
    if (paper != 'portrait' && paper != 'landscape') {
      setState(() {
        _notice = l10n.evalChooseOrientation;
        _noticeIsError = true;
      });
      return null;
    }
    final reportName =
        evaluation.reportName ?? evaluation.request.reportNameFor(DateTime.now());
    try {
      await renameEvaluationReportFiles(
        reportDirectory: evaluation.reportDirectory,
        reportName: reportName,
        paper: paper,
      );
      return reportName;
    } on EvaluationFolderException catch (error) {
      if (!mounted) return null;
      setState(() {
        _notice = _folderError(l10n, error);
        _noticeIsError = true;
      });
      return null;
    }
  }

  Future<void> _writeCover(
    EvaluationCase evaluation,
    String reportName,
    CoverFormValues values,
  ) async {
    final l10n = AppLocalizations.of(context);
    final python = pythonExecutableNearLayout(
      '${evaluation.reportDirectory}${Platform.pathSeparator}layout.json',
    );
    if (python == null) throw FormatException(l10n.missingVenv);
    final fieldsFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}cover-${DateTime.now().microsecondsSinceEpoch}.json',
    );
    await fieldsFile.writeAsString(jsonEncode(values.toJson()), encoding: utf8);
    try {
      final pptx =
          '${evaluation.reportDirectory}${Platform.pathSeparator}$reportName.pptx';
      final result = await reportSession.run(python, [
        'fill-cover',
        pptx,
        '--fields',
        fieldsFile.path,
      ]);
      if (result.exitCode != 0) {
        final detail = '${result.stderr}'.trim();
        throw FormatException(detail.isEmpty ? l10n.coverWriteFailed : detail);
      }
    } finally {
      if (await fieldsFile.exists()) await fieldsFile.delete();
    }
  }

  Future<void> _writeEquipment(EvaluationCase evaluation, String reportName) async {
    final l10n = AppLocalizations.of(context);
    final xlsm = await findEquipmentXlsm(
      reportDirectory: evaluation.reportDirectory,
      reportName: reportName,
    );
    if (xlsm == null) throw FormatException(l10n.equipmentXlsmMissing);
    final python = pythonExecutableNearLayout(
      '${evaluation.reportDirectory}${Platform.pathSeparator}layout.json',
    );
    if (python == null) throw FormatException(l10n.missingVenv);
    final pptx =
        '${evaluation.reportDirectory}${Platform.pathSeparator}$reportName.pptx';
    final result = await reportSession.run(python, [
      'fill-equipment',
      pptx,
      '--xlsm',
      xlsm,
    ]);
    if (result.exitCode != 0) {
      final detail = '${result.stderr}'.trim();
      throw FormatException(detail.isEmpty ? l10n.equipmentWriteFailed : detail);
    }
  }

  String _folderError(AppLocalizations l10n, EvaluationFolderException error) {
    switch (error.failure) {
      case EvaluationFolderFailure.rootMissing:
        return l10n.evalRootMissing;
      case EvaluationFolderFailure.templateMissing:
        return l10n.evalTemplateMissing;
      case EvaluationFolderFailure.createFailed:
        final detail = error.detail;
        if (detail == null || detail.isEmpty) return l10n.evalCreateFailed;
        return '${l10n.evalCreateFailed}\n$detail';
      case EvaluationFolderFailure.reportFileMissing:
        return l10n.evalReportFileMissing;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final l10n = AppLocalizations.of(context);
    final evaluation = state.evaluationCase;
    final busy = state.busy || _writing;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.documentsTitle,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(l10n.documentsBody),
              const SizedBox(height: 20),
              if (evaluation == null)
                Text(l10n.documentsMissing)
              else ...[
                Text('${l10n.evalReportName}: ${evaluation.reportName ?? evaluation.request.reportNameFor(DateTime.now())}'),
                const SizedBox(height: 4),
                Text('${l10n.evalDestination}: ${evaluation.reportDirectory}'),
                const SizedBox(height: 20),
                FilledButton.icon(
                  key: const Key('documents-next'),
                  onPressed: busy ? null : _writeAndContinue,
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  label: Text(_writing ? l10n.coverWriting : l10n.stepNext),
                ),
              ],
              if (_notice != null) ...[
                const SizedBox(height: 16),
                Text(
                  _notice!,
                  key: const Key('documents-notice'),
                  style: TextStyle(
                    color: _noticeIsError
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
