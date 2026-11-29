import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show pickFolder, pickPreviewFile, pythonExecutableNearLayout, reportSession;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/cover_form_dialog.dart';

/// Step 1: 新規プロジェクトを作るか、既存を開くかの入り口。
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  String _paper = 'landscape';
  String _preset = 'horizontal-2';
  bool _choosing = false;
  bool _preparing = false;
  EvaluationRequest? _request;
  EvaluationCase? _evaluationCase;
  String? _notice;
  bool _noticeIsError = false;

  Future<void> _runOnce(Future<void> Function() action) async {
    if (_choosing) return;
    setState(() => _choosing = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  void _showNotice(String message, {required bool isError}) {
    setState(() {
      _notice = message;
      _noticeIsError = isError;
    });
  }

  Future<void> _readClipboard() async {
    final l10n = AppLocalizations.of(context);
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _showNotice(l10n.evalClipboardEmpty, isError: true);
      return;
    }
    final request = parseEvaluationRequest(text);
    if (request == null) {
      setState(() {
        _request = null;
        _evaluationCase = null;
      });
      _showNotice(l10n.evalUnreadable, isError: true);
      return;
    }
    setState(() {
      _request = request;
      _evaluationCase = null;
      _notice = null;
    });
  }

  Future<void> _createFolder() async {
    final request = _request;
    if (request == null || _preparing) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _preparing = true;
      _notice = l10n.evalCreatingFolder;
      _noticeIsError = false;
    });
    try {
      final defaults = AppSettings.instance.defaults;
      final created = await createEvaluationCase(
        request: request,
        rootPath: defaults.caseRootOrDefault,
        masterFolder: defaults.masterFolderOrNull,
      );
      if (!mounted) return;
      setState(() => _evaluationCase = created);
      // フォルダを作り直したときは、同じ案件名の古い編集用フォルダを残さない。
      if (!created.alreadyExisted) {
        await clearEditorWorkspace(created.reportDirectory);
      }
      final reportName = await _renameSelectedTemplates(created);
      if (!mounted || reportName == null) return;
      _showNotice(
        created.alreadyExisted ? l10n.evalFolderExists : l10n.evalFilesRenamed,
        isError: false,
      );
    } on EvaluationFolderException catch (error) {
      if (!mounted) return;
      _showNotice(_folderError(l10n, error), isError: true);
    } catch (error) {
      if (!mounted) return;
      _showNotice(error.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _preparing = false);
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

  /// 選ばれている縦横で、評価フォルダの pptx と xlsm をリネームする。
  ///
  /// 付けたレポート名を返す。向きが未選択、またはファイルが無いときは null。
  Future<String?> _renameSelectedTemplates(EvaluationCase evaluation) async {
    final l10n = AppLocalizations.of(context);
    if (_paper != 'portrait' && _paper != 'landscape') {
      _showNotice(l10n.evalChooseOrientation, isError: true);
      return null;
    }
    final reportName =
        evaluation.reportName ??
        evaluation.request.reportNameFor(DateTime.now());
    try {
      await renameEvaluationReportFiles(
        reportDirectory: evaluation.reportDirectory,
        reportName: reportName,
        paper: _paper,
      );
      return reportName;
    } on EvaluationFolderException catch (error) {
      if (!mounted) return null;
      _showNotice(_folderError(l10n, error), isError: true);
      return null;
    } catch (error) {
      if (!mounted) return null;
      _showNotice(error.toString(), isError: true);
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
    if (python == null) {
      throw FormatException(l10n.missingVenv);
    }
    final fieldsFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}cover-${DateTime.now().microsecondsSinceEpoch}.json',
    );
    await fieldsFile.writeAsString(
      jsonEncode(values.toJson()),
      encoding: utf8,
    );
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
      if (await fieldsFile.exists()) {
        await fieldsFile.delete();
      }
    }
  }

  Future<void> _writeEquipment(
    EvaluationCase evaluation,
    String reportName,
  ) async {
    final l10n = AppLocalizations.of(context);
    final xlsm = await findEquipmentXlsm(
      reportDirectory: evaluation.reportDirectory,
      reportName: reportName,
    );
    if (xlsm == null) {
      throw FormatException(l10n.equipmentXlsmMissing);
    }
    final python = pythonExecutableNearLayout(
      '${evaluation.reportDirectory}${Platform.pathSeparator}layout.json',
    );
    if (python == null) {
      throw FormatException(l10n.missingVenv);
    }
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
      throw FormatException(
        detail.isEmpty ? l10n.equipmentWriteFailed : detail,
      );
    }
  }

  Future<void> _openEditor(String reportDirectory, String reportPath) async {
    final workspace = editorWorkspaceFor(reportDirectory);
    await rememberEvaluationDirectory(
      workspace: workspace,
      evaluationDirectory: reportDirectory,
    );
    await rememberEvaluationReport(
      workspace: workspace,
      reportPath: reportPath,
    );
    final projectFile = File(
      '$workspace${Platform.pathSeparator}project.json',
    );
    final service = AppScope.serviceOf(context);
    final existingPaper = await readWorkspacePaper(workspace);
    // 選んだ縦横と違う作業フォルダが残っているときは作り直す。
    if (await projectFile.exists() && existingPaper == _paper) {
      await service.openProject(projectFile.path);
      return;
    }
    await service.createProject(
      directory: workspace,
      paper: _paper,
      preset: _preset,
      replace: await projectFile.exists(),
    );
  }

  Future<void> _createIn(String path) async {
    final service = AppScope.serviceOf(context);
    final projectFile = File('$path${Platform.pathSeparator}project.json');
    if (await projectFile.exists()) {
      if (!mounted) return;
      final choice = await _askExistingProject(context);
      if (!mounted || choice == null) return;
      if (choice == 'open') {
        await service.openProject(projectFile.path);
        return;
      }
      await service.createProject(
        directory: path,
        paper: _paper,
        preset: _preset,
        replace: true,
      );
      return;
    }
    await service.createProject(
      directory: path,
      paper: _paper,
      preset: _preset,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final l10n = AppLocalizations.of(context);
    final busy = state.busy || _choosing || _preparing;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1040),
        child: Padding(
          padding: const EdgeInsets.all(AppDims.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Text(
                l10n.startHeadline,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                l10n.startSubtitle,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _NewProjectCard(
                        paper: _paper,
                        preset: _preset,
                        busy: busy,
                        request: _request,
                        evaluationCase: _evaluationCase,
                        onPaperChanged: (value) =>
                            setState(() => _paper = value),
                        onPresetChanged: (value) =>
                            setState(() => _preset = value),
                        onReadClipboard: _readClipboard,
                        onCreateFolder: _createFolder,
                        onCreateInFolder: () {
                          final evaluation = _evaluationCase;
                          if (evaluation == null) return;
                          final l10n = AppLocalizations.of(context);
                          _runOnce(() async {
                            final reportName = await _renameSelectedTemplates(
                              evaluation,
                            );
                            if (reportName == null || !mounted) return;
                            final values = await showCoverFormDialog(
                              context,
                              request: evaluation.request,
                              reportName: reportName,
                            );
                            if (values == null || !mounted) return;
                            try {
                              _showNotice(l10n.coverWriting, isError: false);
                              await _writeCover(evaluation, reportName, values);
                              if (!mounted) return;
                              _showNotice(l10n.equipmentWriting, isError: false);
                              await _writeEquipment(evaluation, reportName);
                            } catch (error) {
                              if (!mounted) return;
                              final message = error is FormatException
                                  ? error.message
                                  : error.toString();
                              _showNotice(message, isError: true);
                              return;
                            }
                            if (!mounted) return;
                            try {
                              await _openEditor(
                                evaluation.reportDirectory,
                                '${evaluation.reportDirectory}${Platform.pathSeparator}$reportName.pptx',
                              );
                            } catch (error) {
                              if (!mounted) return;
                              final recorded = AppScope.stateOf(
                                context,
                              ).errorMessage;
                              if (recorded != null) return;
                              final message = error is FormatException
                                  ? error.message
                                  : error.toString();
                              _showNotice(message, isError: true);
                            }
                          });
                        },
                        onChooseFolder: () => _runOnce(() async {
                          final path = await pickFolder();
                          if (path == null || !mounted) return;
                          await _createIn(path);
                        }),
                      ),
                    ),
                    const SizedBox(width: AppDims.gutter),
                    Expanded(
                      child: _OpenProjectCard(
                        busy: busy,
                        onOpen: () => _runOnce(() async {
                          final file = await pickPreviewFile();
                          if (file == null || !mounted) return;
                          final target = file.toLowerCase().endsWith('.json')
                              ? file
                              : _asProjectJson(file);
                          await service.openProject(target);
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              if (_notice != null) ...[
                const SizedBox(height: 12),
                _NoticeBanner(message: _notice!, isError: _noticeIsError),
              ],
              if (state.errorMessage != null) ...[
                const SizedBox(height: 12),
                _NoticeBanner(message: state.errorMessage!, isError: true),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _askExistingProject(BuildContext context) {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext);
        return AlertDialog(
          title: Text(l10n.existingProjectTitle),
          content: Text(l10n.existingProjectBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              key: const Key('start-open-existing'),
              onPressed: () => Navigator.of(dialogContext).pop('open'),
              child: Text(l10n.openExisting),
            ),
            FilledButton(
              key: const Key('start-replace-existing'),
              onPressed: () => Navigator.of(dialogContext).pop('replace'),
              child: Text(l10n.recreateProject),
            ),
          ],
        );
      },
    );
  }

  String _asProjectJson(String pptx) {
    // PPTX を選んだときは隣の project.json を推定する。
    final directory = File(pptx).parent.path;
    return '$directory${Platform.pathSeparator}project.json';
  }
}

class _NewProjectCard extends StatelessWidget {
  const _NewProjectCard({
    required this.paper,
    required this.preset,
    required this.busy,
    required this.request,
    required this.evaluationCase,
    required this.onPaperChanged,
    required this.onPresetChanged,
    required this.onReadClipboard,
    required this.onCreateFolder,
    required this.onCreateInFolder,
    required this.onChooseFolder,
  });

  final String paper;
  final String preset;
  final bool busy;
  final EvaluationRequest? request;
  final EvaluationCase? evaluationCase;
  final ValueChanged<String> onPaperChanged;
  final ValueChanged<String> onPresetChanged;
  final VoidCallback onReadClipboard;
  final VoidCallback onCreateFolder;
  final VoidCallback onCreateInFolder;
  final VoidCallback onChooseFolder;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prepared = evaluationCase != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.add_circle_outline),
                const SizedBox(width: 8),
                Text(
                  l10n.newProject,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.evalSectionTitle,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.evalSectionBody,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    if (request == null)
                      FilledButton.icon(
                        key: const Key('start-read-clipboard'),
                        onPressed: busy ? null : onReadClipboard,
                        icon: const Icon(Icons.content_paste, size: 18),
                        label: Text(l10n.evalReadClipboard),
                      )
                    else ...[
                      _RequestSummary(request: request!, l10n: l10n),
                      if (evaluationCase?.reportName case final reportName?) ...[
                        const SizedBox(height: 8),
                        _LabeledValue(
                          label: l10n.evalReportName,
                          value: reportName,
                        ),
                      ],
                      const SizedBox(height: 8),
                      TextButton(
                        key: const Key('start-read-again'),
                        onPressed: busy ? null : onReadClipboard,
                        child: Text(l10n.evalReadAgain),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Text(
                      l10n.paper,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ChoiceChip(
                          label: l10n.paperBlank,
                          selected: paper == '16x9',
                          onSelected: () => onPaperChanged('16x9'),
                        ),
                        _ChoiceChip(
                          label: l10n.paperLandscape,
                          selected: paper == 'landscape',
                          onSelected: () => onPaperChanged('landscape'),
                        ),
                        _ChoiceChip(
                          label: l10n.paperPortrait,
                          selected: paper == 'portrait',
                          onSelected: () => onPaperChanged('portrait'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text(
                      l10n.firstSlideTemplate,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _ChoiceChip(
                          label: l10n.presetSingle,
                          selected: preset == 'horizontal-1',
                          onSelected: () => onPresetChanged('horizontal-1'),
                        ),
                        _ChoiceChip(
                          label: l10n.presetHorizontal2,
                          selected: preset == 'horizontal-2',
                          onSelected: () => onPresetChanged('horizontal-2'),
                        ),
                        _ChoiceChip(
                          label: l10n.presetHorizontal3,
                          selected: preset == 'horizontal-3',
                          onSelected: () => onPresetChanged('horizontal-3'),
                        ),
                        _ChoiceChip(
                          label: l10n.presetGrid,
                          selected: preset == 'grid-2x2',
                          onSelected: () => onPresetChanged('grid-2x2'),
                        ),
                        _ChoiceChip(
                          label: l10n.presetZoom,
                          selected: preset == 'overall-zoom',
                          onSelected: () => onPresetChanged('overall-zoom'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.folder_outlined, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    prepared ? l10n.evalPreparedHint : l10n.createHint,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            if (prepared) ...[
              const SizedBox(height: 6),
              Text(
                '${l10n.evalDestination}: ${evaluationCase!.reportDirectory}',
                key: const Key('eval-destination'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (request != null && !prepared)
                  FilledButton.icon(
                    key: const Key('start-create-folder'),
                    onPressed: busy ? null : onCreateFolder,
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: Text(l10n.evalCreateFolder),
                  ),
                if (prepared)
                  FilledButton.icon(
                    key: const Key('start-create'),
                    onPressed: busy ? null : onCreateInFolder,
                    icon: const Icon(Icons.rocket_launch, size: 18),
                    label: Text(l10n.evalCreateInFolder),
                  ),
                OutlinedButton.icon(
                  key: const Key('start-choose-folder'),
                  onPressed: busy ? null : onChooseFolder,
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: Text(l10n.evalChooseOtherFolder),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestSummary extends StatelessWidget {
  const _RequestSummary({required this.request, required this.l10n});

  final EvaluationRequest request;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('eval-summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LabeledValue(label: l10n.evalDealNo, value: request.projectNo),
        _LabeledValue(label: l10n.evalAccount, value: request.accountName),
        _LabeledValue(label: l10n.evalProject, value: request.projectName),
        _LabeledValue(
          label: l10n.evalContact,
          value: request.contactWithHonorific,
        ),
        if (request.itemName.isNotEmpty)
          _LabeledValue(label: l10n.coverProduct, value: request.itemName),
        if (request.workSize.isNotEmpty)
          _LabeledValue(label: l10n.coverSize, value: request.workSize),
        if (request.inspection.isNotEmpty)
          _LabeledValue(
            label: l10n.coverInspection,
            value: request.inspection,
          ),
        _LabeledValue(label: l10n.evalFolder, value: request.folderName),
      ],
    );
  }
}

class _LabeledValue extends StatelessWidget {
  const _LabeledValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text('$label: $value', style: style),
    );
  }
}

class _OpenProjectCard extends StatelessWidget {
  const _OpenProjectCard({required this.busy, required this.onOpen});

  final bool busy;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.folder_open_outlined),
                const SizedBox(width: 8),
                Text(
                  l10n.openProjectTitle,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              l10n.openProjectBody,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const Spacer(),
            FilledButton.icon(
              key: const Key('start-open'),
              onPressed: busy ? null : onOpen,
              icon: const Icon(Icons.file_open_outlined, size: 18),
              label: Text(l10n.openProjectButton),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  const _NoticeBanner({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = isError ? scheme.error : scheme.primary;
    final background = isError
        ? scheme.errorContainer.withValues(alpha: 0.4)
        : scheme.primaryContainer.withValues(alpha: 0.5);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color),
      ),
      child: Row(
        children: [
          Icon(
            isError ? Icons.error_outline : Icons.check_circle_outline,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              key: const Key('start-error'),
              style: TextStyle(
                color: isError ? scheme.onErrorContainer : scheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
