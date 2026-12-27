import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show pythonExecutableNearLayout, reportSession;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/error_text.dart';
import 'package:smart_report_preview/widgets/notice_banner.dart';
import 'package:smart_report_preview/widgets/cover_form_dialog.dart';
import 'package:smart_report_preview/widgets/cover_form_panel.dart';
import 'package:smart_report_preview/widgets/workflow_guide.dart';

/// 表紙・評価結果と、機器リスト・カメラ視野を評価レポートへ書く。
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({super.key});

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  bool _writing = false;
  String? _notice;
  String? _noticeDetail;
  bool _noticeIsError = false;
  CoverFormValues? _coverValues;
  Future<Map<String, String>>? _initialCover;
  Future<String?>? _equipmentXlsmFuture;
  String? _originalCover;
  String? _formCase;
  var _formKey = GlobalKey<CoverFormPanelState>();

  Future<String?> _lookupEquipmentXlsm(
    EvaluationCase evaluation,
    String reportName,
  ) {
    return findEquipmentXlsm(
      reportDirectory: evaluation.reportDirectory,
      reportName: reportName,
    );
  }

  Future<void> _writeAndContinue() async {
    final state = AppScope.stateOf(context);
    final evaluation = state.evaluationCase;
    final values = _coverValues;
    if (evaluation == null || values == null || _writing) return;
    if (_formKey.currentState?.validate() != true) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _writing = true;
      _notice = l10n.coverWriting;
      _noticeDetail = null;
      _noticeIsError = false;
    });
    try {
      final prepared = await _prepareCoverWrite(evaluation, state.paper);
      if (prepared == null || !mounted) return;
      final reportName = await _rename(evaluation, state.paper);
      if (reportName == null || !mounted) return;
      await _writeCover(
        evaluation,
        reportName,
        values,
        python: prepared.python,
        xlsm: prepared.xlsm,
      );
      if (!mounted) return;
      _originalCover = jsonEncode(values.toJson());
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
      setState(() {
        _notice = l10n.coverWritten;
        _noticeDetail = null;
        _noticeIsError = false;
      });
    } catch (error) {
      if (!mounted) return;
      final humanized = humanizeError(error, generic: l10n.errorGeneric);
      setState(() {
        _notice = humanized.headline;
        _noticeDetail = humanized.detail;
        _noticeIsError = true;
      });
    } finally {
      if (mounted) setState(() => _writing = false);
    }
  }

  Future<({String python, String xlsm})?> _prepareCoverWrite(
    EvaluationCase evaluation,
    String paper,
  ) async {
    final l10n = AppLocalizations.of(context);
    if (paper != 'portrait' && paper != 'landscape') {
      setState(() {
        _notice = l10n.evalChooseOrientation;
        _noticeDetail = null;
        _noticeIsError = true;
      });
      return null;
    }
    final reportName =
        evaluation.reportName ??
        evaluation.request.reportNameFor(DateTime.now());
    final xlsm = await findEquipmentXlsm(
      reportDirectory: evaluation.reportDirectory,
      reportName: reportName,
    );
    if (xlsm == null) throw FormatException(l10n.equipmentXlsmMissing);
    final python = pythonExecutableNearLayout(
      '${evaluation.reportDirectory}${Platform.pathSeparator}layout.json',
    );
    if (python == null) throw FormatException(l10n.missingVenv);
    return (python: python, xlsm: xlsm);
  }

  Future<String?> _rename(EvaluationCase evaluation, String paper) async {
    final l10n = AppLocalizations.of(context);
    if (paper != 'portrait' && paper != 'landscape') {
      setState(() {
        _notice = l10n.evalChooseOrientation;
        _noticeDetail = null;
        _noticeIsError = true;
      });
      return null;
    }
    final reportName =
        evaluation.reportName ??
        evaluation.request.reportNameFor(DateTime.now());
    try {
      await renameEvaluationReportFiles(
        reportDirectory: evaluation.reportDirectory,
        reportName: reportName,
        paper: paper,
      );
      return reportName;
    } on EvaluationFolderException catch (error) {
      if (!mounted) return null;
      final humanized = humanizeError(
        _folderError(l10n, error),
        generic: l10n.errorGeneric,
      );
      setState(() {
        _notice = humanized.headline;
        _noticeDetail = humanized.detail;
        _noticeIsError = true;
      });
      return null;
    }
  }

  void _reloadCoverForm() {
    final state = AppScope.stateOf(context);
    final evaluation = state.evaluationCase;
    if (evaluation == null) return;
    final l10n = AppLocalizations.of(context);
    final reportName =
        evaluation.reportName ??
        evaluation.request.reportNameFor(DateTime.now());
    setState(() {
      _formKey = GlobalKey<CoverFormPanelState>();
      _initialCover = _readCover(evaluation, reportName, l10n);
    });
  }

  Future<Map<String, String>> _readCover(
    EvaluationCase evaluation, String reportName, AppLocalizations l10n,
  ) async {
    final directory = evaluation.reportDirectory;
    final pptx = File('$directory${Platform.pathSeparator}$reportName.pptx');
    if (!await pptx.exists()) return {};
    final python = pythonExecutableNearLayout('$directory${Platform.pathSeparator}layout.json');
    if (python == null) throw FormatException(l10n.missingVenv);
    final result = await reportSession.run(python, ['fill-cover', pptx.path, '--read']);
    if (result.exitCode != 0) throw FormatException(result.stderr.toString());
    return Map<String, String>.from(jsonDecode(result.stdout.toString()) as Map);
  }

  Future<void> _writeCover(
    EvaluationCase evaluation,
    String reportName,
    CoverFormValues values, {
    required String python,
    required String xlsm,
  }) async {
    final l10n = AppLocalizations.of(context);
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
        if (_originalCover == jsonEncode(values.toJson())) '--keep-cover',
        '--xlsm',
        xlsm,
      ]);
      if (result.exitCode != 0) {
        final detail = '${result.stderr}'.trim();
        throw FormatException(detail.isEmpty ? l10n.coverWriteFailed : detail);
      }
    } finally {
      if (await fieldsFile.exists()) await fieldsFile.delete();
    }
  }

  Future<void> _openEquipmentList(EvaluationCase evaluation) async {
    final l10n = AppLocalizations.of(context);
    final reportName =
        evaluation.reportName ??
        evaluation.request.reportNameFor(DateTime.now());
    final xlsm = await findEquipmentXlsm(
      reportDirectory: evaluation.reportDirectory,
      reportName: reportName,
    );
    if (!mounted) return;
    if (xlsm == null) {
      setState(() {
        _notice = l10n.equipmentXlsmMissing;
        _noticeDetail = null;
        _noticeIsError = true;
      });
      return;
    }
    await _openPath(xlsm);
  }

  Future<void> _openCaseFolder(EvaluationCase evaluation) async {
    await _openPath(evaluation.reportDirectory);
  }

  Future<void> _openPath(String path) async {
    final l10n = AppLocalizations.of(context);
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', [
          '/c',
          'start',
          '',
          path,
        ], runInShell: false);
      } else if (Platform.isMacOS) {
        await Process.start('open', [path]);
      } else {
        await Process.start('xdg-open', [path]);
      }
    } catch (error) {
      if (!mounted) return;
      final humanized = humanizeError(
        '${l10n.documentsOpenFailed}\n$error',
        generic: l10n.errorGeneric,
      );
      setState(() {
        _notice = humanized.headline;
        _noticeDetail = humanized.detail;
        _noticeIsError = true;
      });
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
    final reportName = evaluation == null
        ? null
        : (evaluation.reportName ??
              evaluation.request.reportNameFor(DateTime.now()));
    final caseKey = evaluation == null
        ? null
        : '${evaluation.reportDirectory}|$reportName';
    if (_formCase != caseKey) {
      _formCase = caseKey;
      if (!_writing) {
        _notice = null;
        _noticeDetail = null;
        _noticeIsError = false;
      }
      _formKey = GlobalKey<CoverFormPanelState>();
      _coverValues = null;
      _originalCover = null;
      _initialCover = evaluation == null || reportName == null
          ? null
          : _readCover(evaluation, reportName, l10n);
      _equipmentXlsmFuture = evaluation == null || reportName == null
          ? null
          : _lookupEquipmentXlsm(evaluation, reportName);
    }
    final xlsmFuture = _equipmentXlsmFuture;
    return WorkflowPage(
      step: WorkflowStep.documents,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (evaluation == null || reportName == null)
            Expanded(child: Center(child: Text(l10n.documentsMissing)))
          else ...[
            Text('${l10n.evalReportName}: $reportName'),
            const SizedBox(height: 2),
            Tooltip(
              message: evaluation.reportDirectory,
              child: Text(
                '${l10n.evalDestination}: ${evaluation.reportDirectory}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              key: ValueKey(caseKey),
              child: FutureBuilder<Map<String, String>>(
                future: _initialCover,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    final humanized = humanizeError(
                      snapshot.error,
                      generic: l10n.errorGeneric,
                    );
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            NoticeBanner(
                              kind: NoticeKind.error,
                              message: humanized.headline,
                              detail: humanized.detail,
                              messageKey: const Key('documents-notice'),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: _reloadCoverForm,
                              child: Text(l10n.layoutReload),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                  return CoverFormPanel(
                    key: _formKey,
                    request: evaluation.request,
                    reportName: reportName,
                    initial: snapshot.requireData,
                    onChanged: (values) {
                      if (snapshot.requireData.isNotEmpty) {
                        _originalCover ??= jsonEncode(values.toJson());
                      }
                      _coverValues = values;
                    },
                  );
                },
              ),
            ),
            if (_notice != null) ...[
              const SizedBox(height: 12),
              NoticeBanner(
                kind: _noticeIsError ? NoticeKind.error : NoticeKind.success,
                message: _notice!,
                detail: _noticeDetail,
                messageKey: const Key('documents-notice'),
                onDismiss: () => setState(() {
                  _notice = null;
                  _noticeDetail = null;
                }),
                autoDismiss: _noticeIsError
                    ? null
                    : const Duration(seconds: 6),
              ),
            ],
            const SizedBox(height: 12),
            FutureBuilder<String?>(
              future: xlsmFuture,
              builder: (context, xlsmSnapshot) {
                final scheme = Theme.of(context).colorScheme;
                final xlsmPath = xlsmSnapshot.data;
                final xlsmMissing =
                    xlsmSnapshot.connectionState == ConnectionState.done &&
                        xlsmPath == null;
                final xlsmName = xlsmPath == null
                    ? l10n.equipmentXlsmMissing
                    : xlsmPath.split(Platform.pathSeparator).last;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.documentsWriteTarget('$reportName.pptx'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      xlsmSnapshot.connectionState != ConnectionState.done &&
                              xlsmPath == null
                          ? (Localizations.localeOf(context).languageCode == 'en'
                                ? 'Loading equipment list…'
                                : '機器リストを読み込んでいます…')
                          : l10n.documentsEquipmentTarget(xlsmName),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        color: xlsmMissing ? scheme.error : null,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('documents-edit-equipment'),
                          onPressed: busy
                              ? null
                              : () => unawaited(_openEquipmentList(evaluation)),
                          icon: const Icon(Icons.table_chart_outlined, size: 18),
                          label: Text(l10n.documentsEditEquipment),
                        ),
                        OutlinedButton.icon(
                          key: const Key('documents-open-folder'),
                          onPressed: busy
                              ? null
                              : () => unawaited(_openCaseFolder(evaluation)),
                          icon: const Icon(Icons.folder_open, size: 18),
                          label: Text(l10n.documentsOpenFolder),
                        ),
                        FilledButton.icon(
                          key: const Key('documents-next'),
                          onPressed: busy
                              ? null
                              : () => unawaited(_writeAndContinue()),
                          icon: const Icon(Icons.arrow_forward, size: 18),
                          label: Text(
                            _writing ? l10n.coverWriting : l10n.coverWrite,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
