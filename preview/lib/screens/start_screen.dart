import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart' show pickFolder;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/theme/app_theme.dart';

/// Step 1: 評価案件フォルダを用意する入り口。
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

  Future<void> _createFolder() => _createFolderAt();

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

  /// 別フォルダを選ぶ: 作成先ルートにするか、既存の評価フォルダとして開く。
  Future<void> _chooseOtherFolder() async {
    final l10n = AppLocalizations.of(context);
    final path = await pickFolder();
    if (path == null || !mounted) return;
    final asExisting = await _tryOpenExistingEvaluationFolder(path);
    if (asExisting) return;
    final request = _request;
    if (request == null) {
      _showNotice(l10n.evalChooseFolderNeedRequest, isError: true);
      return;
    }
    await _createFolderAt(rootPath: path);
  }

  /// 選んだ場所が既に評価フォルダなら、案件として読み込んで表紙へ進める。
  Future<bool> _tryOpenExistingEvaluationFolder(String path) async {
    final l10n = AppLocalizations.of(context);
    final reportDir = Directory(reportDirectoryOf(Directory(path)));
    if (!await reportDir.exists()) return false;
    final hasPptx = await reportDir
        .list()
        .any((e) => e is File && e.path.toLowerCase().endsWith('.pptx'));
    final hasXlsm = await findEquipmentXlsm(reportDirectory: reportDir.path);
    if (!hasPptx && hasXlsm == null) return false;

    var request = _request;
    if (request == null) {
      final requestFile = File(
        '${Directory(path).path}${Platform.pathSeparator}評価依頼書.txt',
      );
      final caseRequest = File(
        '${Directory(path).parent.path}${Platform.pathSeparator}評価依頼書.txt',
      );
      for (final file in [requestFile, caseRequest]) {
        if (!await file.exists()) continue;
        final bytes = await file.readAsBytes();
        final text = _decodeRequestText(bytes);
        request = parseEvaluationRequest(text);
        if (request != null) break;
      }
    }
    if (request == null) {
      _showNotice(l10n.evalChooseFolderNeedRequest, isError: true);
      return true;
    }

    final caseDirectory = reportDir.path.endsWith('${Platform.pathSeparator}評価')
        ? File(reportDir.path).parent.path
        : path;
    var named = EvaluationCase(
      request: request,
      caseDirectory: caseDirectory,
      reportDirectory: reportDir.path,
      alreadyExisted: true,
    );
    setState(() {
      _request = request;
      _evaluationCase = named;
    });
    final reportName = await _renameSelectedTemplates(named);
    if (!mounted || reportName == null) return true;
    named = EvaluationCase(
      request: request,
      caseDirectory: named.caseDirectory,
      reportDirectory: named.reportDirectory,
      alreadyExisted: true,
      reportName: reportName,
    );
    setState(() => _evaluationCase = named);
    final appState = AppScope.stateOf(context);
    appState.setPaper(_paper);
    appState.setReportPreset(_preset);
    appState.setEvaluationCase(named);
    appState.reach(WorkflowStep.documents);
    _showNotice(l10n.evalFolderExists, isError: false);
    return true;
  }

  String _decodeRequestText(List<int> bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          bytes[i] | (bytes[i + 1] << 8),
      ]);
    }
    return String.fromCharCodes(bytes);
  }

  /// 既存フォルダがあるとき: 上書き / 既存を使う / キャンセル。
  Future<_ExistingFolderAction?> _askExistingFolderAction() async {
    final l10n = AppLocalizations.of(context);
    return showDialog<_ExistingFolderAction>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.evalOverwriteTitle),
          content: Text(l10n.evalOverwriteBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(_ExistingFolderAction.reuse),
              child: Text(l10n.evalUseExisting),
            ),
            FilledButton(
              onPressed: () => Navigator.of(
                dialogContext,
              ).pop(_ExistingFolderAction.overwrite),
              child: Text(l10n.evalOverwrite),
            ),
          ],
        );
      },
    );
  }

  Future<void> _createFolderAt({String? rootPath}) async {
    final request = _request;
    if (request == null || _preparing) return;
    final l10n = AppLocalizations.of(context);
    final defaults = AppSettings.instance.defaults;
    final root = rootPath ?? defaults.caseRootOrDefault;
    final existing = findExistingCase(Directory(root), request.projectNo);
    var overwrite = false;
    if (existing != null) {
      final action = await _askExistingFolderAction();
      if (!mounted || action == null) return;
      if (action == _ExistingFolderAction.reuse) {
        await _openExistingCase(existing, request);
        return;
      }
      overwrite = true;
    }
    setState(() {
      _preparing = true;
      _notice = l10n.evalCreatingFolder;
      _noticeIsError = false;
    });
    try {
      final created = await createEvaluationCase(
        request: request,
        rootPath: root,
        masterFolder: defaults.masterFolderOrNull,
        overwrite: overwrite,
      );
      if (!mounted) return;
      setState(() => _evaluationCase = created);
      await clearEditorWorkspace(created.reportDirectory);
      final reportName = await _renameSelectedTemplates(created);
      if (!mounted || reportName == null) return;
      final named = EvaluationCase(
        request: created.request,
        caseDirectory: created.caseDirectory,
        reportDirectory: created.reportDirectory,
        alreadyExisted: false,
        reportName: reportName,
      );
      setState(() {
        _evaluationCase = named;
        // 上書き時は画面で選んだ用紙・型のまま
      });
      final appState = AppScope.stateOf(context);
      appState.setPaper(_paper);
      appState.setReportPreset(_preset);
      appState.setEvaluationCase(named);
      appState.reach(WorkflowStep.documents);
      _showNotice(
        overwrite ? l10n.evalFolderOverwritten : l10n.evalFilesRenamed,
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

  /// 既存フォルダを使う: 評価レポートをバックアップし、用紙・型を読んで進む。
  Future<void> _openExistingCase(
    Directory caseDirectory,
    EvaluationRequest request,
  ) async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _preparing = true;
      _notice = l10n.evalOpeningExisting;
      _noticeIsError = false;
    });
    try {
      final reportDirectory = reportDirectoryOf(caseDirectory);
      final existing = await prepareExistingEvaluationReport(
        reportDirectory: reportDirectory,
      );
      final workspace = editorWorkspaceFor(reportDirectory);
      final workspacePaper = await readWorkspacePaper(workspace);
      final workspacePreset = await readWorkspacePreset(workspace);
      final paper = workspacePaper ?? existing.paper;
      final preset = workspacePreset ?? _preset;
      // テンプレ名のままなら、読み取った向きでレポート名に揃える
      var reportName = existing.reportName;
      if (reportName.startsWith('評価レポートPPT版_')) {
        reportName = request.reportNameFor(DateTime.now());
        await renameEvaluationReportFiles(
          reportDirectory: reportDirectory,
          reportName: reportName,
          paper: paper,
        );
      }
      if (!mounted) return;
      setState(() {
        _paper = paper;
        _preset = preset;
      });
      final named = EvaluationCase(
        request: request,
        caseDirectory: caseDirectory.path,
        reportDirectory: reportDirectory,
        alreadyExisted: true,
        reportName: reportName,
      );
      setState(() => _evaluationCase = named);
      final appState = AppScope.stateOf(context);
      appState.setPaper(paper);
      appState.setReportPreset(preset);
      appState.setEvaluationCase(named);
      appState.reach(WorkflowStep.documents);
      _showNotice(l10n.evalFolderReused, isError: false);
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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final l10n = AppLocalizations.of(context);
    final busy = state.busy || _choosing || _preparing;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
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
                child: _NewProjectCard(
                  paper: _paper,
                  preset: _preset,
                  busy: busy,
                  request: _request,
                  evaluationCase: _evaluationCase,
                  onPaperChanged: (value) {
                    setState(() => _paper = value);
                    AppScope.stateOf(context).setPaper(value);
                  },
                  onPresetChanged: (value) {
                    setState(() => _preset = value);
                    AppScope.stateOf(context).setReportPreset(value);
                  },
                  onReadClipboard: _readClipboard,
                  onCreateFolder: _createFolder,
                  onNext: () {
                    final appState = AppScope.stateOf(context);
                    appState.setPaper(_paper);
                    appState.setReportPreset(_preset);
                    appState.setStep(WorkflowStep.documents);
                  },
                  onChooseFolder: () => _runOnce(_chooseOtherFolder),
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
    required this.onNext,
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
  final VoidCallback onNext;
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
                    key: const Key('start-next'),
                    onPressed: busy ? null : onNext,
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: Text(l10n.stepNext),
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

enum _ExistingFolderAction { overwrite, reuse }
