import 'dart:async';
import 'dart:io';

import 'package:smart_report_preview/widgets/step_header.dart' show confirmUnsavedEdits;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart' show pickFolder, reportSession;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/error_text.dart';
import 'package:smart_report_preview/widgets/notice_banner.dart';
import 'package:smart_report_preview/recent_cases.dart';
import 'package:smart_report_preview/widgets/preset_thumbnail.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/workflow_guide.dart';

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
  String? _noticeDetail;
  bool _noticeIsError = false;
  List<RecentCase> _recentCases = [];
  Set<String> _missingRecent = {};
  int _recentGeneration = 0;
  WorkflowStep? _seenStep;

  @override
  void initState() {
    super.initState();
    unawaited(_loadRecent());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final step = AppScope.stateOf(context).step;
    if (_seenStep != null &&
        _seenStep != WorkflowStep.start &&
        step == WorkflowStep.start) {
      unawaited(_loadRecent());
    }
    _seenStep = step;
  }

  Future<void> _loadRecent() async {
    final generation = ++_recentGeneration;
    final items = await RecentCases.load();
    final exists = await Future.wait([
      for (final item in items) Directory(item.caseDirectory).exists(),
    ]);
    if (!mounted || generation != _recentGeneration) return;
    setState(() {
      _recentCases = items;
      _missingRecent = {
        for (var i = 0; i < items.length; i++)
          if (!exists[i]) items[i].caseDirectory,
      };
    });
  }

  Future<void> _recordRecent(EvaluationCase evaluation) async {
    await RecentCases.record(
      RecentCase(
        caseDirectory: evaluation.caseDirectory,
        projectNo: evaluation.request.projectNo,
        accountName: evaluation.request.accountName,
        projectName: evaluation.request.projectName,
        openedAt: DateTime.now(),
      ),
    );
    await _loadRecent();
  }

  Future<void> _runOnce(Future<void> Function() action) async {
    if (_choosing) return;
    setState(() => _choosing = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _choosing = false);
    }
  }

  void _showNotice(String message, {required bool isError, String? detail}) {
    setState(() {
      _notice = message;
      _noticeDetail = detail;
      _noticeIsError = isError;
    });
  }

  void _showErrorNotice(Object error, AppLocalizations l10n) {
    final humanized = humanizeError(error, generic: l10n.errorGeneric);
    _showNotice(
      humanized.headline,
      isError: true,
      detail: humanized.detail,
    );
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
      _noticeDetail = null;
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
      final folderMsg = _folderError(l10n, error);
      final humanized = humanizeError(folderMsg, generic: l10n.errorGeneric);
      _showNotice(
        humanized.headline,
        isError: true,
        detail: humanized.detail,
      );
      return null;
    } catch (error) {
      if (!mounted) return null;
      _showErrorNotice(error, l10n);
      return null;
    }
  }

  Future<EvaluationRequest?> _readRequestFile(Directory caseDirectory) async {
    final requestFile = File(
      '${caseDirectory.path}${Platform.pathSeparator}評価依頼書.txt',
    );
    if (!await requestFile.exists()) return null;
    return parseEvaluationRequest(
      _decodeRequestText(await requestFile.readAsBytes()),
    );
  }

  Future<void> _showRecentDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    await _loadRecent();
    if (!mounted || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          title: Text(l10n.startRecentTitle),
          content: SizedBox(
            width: 420,
            child: _RecentCaseList(
              entries: _recentCases,
              missing: _missingRecent,
              onOpen: (entry) {
                Navigator.pop(dialogContext);
                unawaited(_openRecent(entry));
              },
              onRemove: (entry) async {
                await RecentCases.remove(entry.caseDirectory);
                await _loadRecent();
                if (dialogContext.mounted) updateDialog(() {});
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.close),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startOpenExisting() async {
    final l10n = AppLocalizations.of(context);
    final path = await pickFolder();
    if (path == null || !mounted) return;
    final opened = await _tryOpenExistingEvaluationFolder(path);
    if (!opened) {
      _showNotice(l10n.startNotACaseFolder, isError: true);
    }
  }

  Future<void> _startCreateElsewhere() async {
    final request = _request;
    if (request == null) return;
    final path = await pickFolder();
    if (path == null || !mounted) return;
    await _createFolderAt(rootPath: path);
  }

  bool _openingRecent = false;

  Future<void> _openRecent(RecentCase entry) async {
    if (_openingRecent || _preparing || _choosing) return;
    if (AppScope.stateOf(context).busy) return;
    _openingRecent = true;
    final l10n = AppLocalizations.of(context);
    try {
      final dir = Directory(entry.caseDirectory);
      if (!await dir.exists()) {
        if (!mounted) return;
        final english = Localizations.localeOf(context).languageCode == 'en';
        setState(() {
          _missingRecent = {..._missingRecent, entry.caseDirectory};
        });
        _showNotice(
          english
              ? 'The case folder could not be found. It may have been moved or deleted, or the drive may be disconnected.'
              : '案件フォルダが見つかりません。移動・削除されたか、保存先のドライブに接続されていない可能性があります。',
          isError: true,
          detail: entry.caseDirectory,
        );
        return;
      }
      final request = await _readRequestFile(dir);
      if (!mounted) return;
      if (request == null) {
        _showNotice(l10n.evalChooseFolderNeedRequest, isError: true);
        return;
      }
      await _openExistingCase(dir, request);
    } catch (error) {
      if (mounted) _showErrorNotice(error, l10n);
    } finally {
      _openingRecent = false;
    }
  }

  /// 選んだ場所が既に評価フォルダなら、案件として読み込んで表紙へ進める。
  Future<bool> _tryOpenExistingEvaluationFolder(String path) async {
    final reportDir = Directory(reportDirectoryOf(Directory(path)));
    if (!await reportDir.exists()) return false;
    final hasPptx = await reportDir
        .list()
        .any((e) => e is File && e.path.toLowerCase().endsWith('.pptx'));
    final hasXlsm = await findEquipmentXlsm(reportDirectory: reportDir.path);
    if (!hasPptx && hasXlsm == null) return false;

    EvaluationRequest? request;
    final caseDirectory = reportDir.path.endsWith('${Platform.pathSeparator}評価')
        ? reportDir.parent
        : Directory(path);
    request = await _readRequestFile(caseDirectory);
    if (!mounted) return false;
    if (request == null) {
      return false;
    }

    await _openExistingCase(caseDirectory, request);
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
    if (!await confirmUnsavedEdits(context) || !mounted) return;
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
      await resolveCaseWorkspace(created.reportDirectory, importLegacy: false);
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
      if (shouldCloseWorkspaceWhenOpeningDifferentCase(
        hasOpenProject: appState.hasOpenProject,
        openReportDirectory: appState.evaluationCase?.reportDirectory,
        targetReportDirectory: named.reportDirectory,
      )) {
        reportSession.close();
        appState.closeProject();
      }
      appState.setPaper(_paper);
      appState.setReportPreset(_preset);
      appState.setEvaluationCase(named);
      appState.reach(WorkflowStep.documents);
      await _recordRecent(named);
      _showNotice(
        overwrite ? l10n.evalFolderOverwritten : l10n.evalFilesRenamed,
        isError: false,
      );
    } on EvaluationFolderException catch (error) {
      if (!mounted) return;
      final folderMsg = _folderError(l10n, error);
      final humanized = humanizeError(folderMsg, generic: l10n.errorGeneric);
      _showNotice(
        humanized.headline,
        isError: true,
        detail: humanized.detail,
      );
    } catch (error) {
      if (!mounted) return;
      _showErrorNotice(error, l10n);
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  /// 既存フォルダを使う: 評価レポートをバックアップし、用紙・型を読んで進む。
  Future<void> _openExistingCase(
    Directory caseDirectory,
    EvaluationRequest request,
  ) async {
    final current = AppScope.stateOf(context).evaluationCase;
    if (current?.reportDirectory != reportDirectoryOf(caseDirectory) &&
        (!await confirmUnsavedEdits(context) || !mounted)) return;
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
      final workspace = await resolveCaseWorkspace(reportDirectory);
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
      if (shouldCloseWorkspaceWhenOpeningDifferentCase(
        hasOpenProject: appState.hasOpenProject,
        openReportDirectory: appState.evaluationCase?.reportDirectory,
        targetReportDirectory: reportDirectory,
      )) {
        reportSession.close();
        appState.closeProject();
      }
      _request = request;
      appState.setPaper(paper);
      appState.setReportPreset(preset);
      appState.setEvaluationCase(named);
      appState.reach(WorkflowStep.documents);
      await _recordRecent(named);
      _showNotice(l10n.evalFolderReused, isError: false);
    } on EvaluationFolderException catch (error) {
      if (!mounted) return;
      final folderMsg = _folderError(l10n, error);
      final humanized = humanizeError(folderMsg, generic: l10n.errorGeneric);
      _showNotice(
        humanized.headline,
        isError: true,
        detail: humanized.detail,
      );
    } catch (error) {
      if (!mounted) return;
      _showErrorNotice(error, l10n);
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final busy = state.busy || _choosing || _preparing;
    return WorkflowPage(
      step: WorkflowStep.start,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 880;
                final card = ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: _NewProjectCard(
                    paper: _paper,
                    preset: _preset,
                    busy: busy,
                    request: _request,
                    evaluationCase: state.evaluationCase == null
                        ? null
                        : _evaluationCase,
                    showRecentButton: !wide,
                    onOpenRecent: () => _showRecentDialog(context),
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
                    onOpenExisting: () => _runOnce(_startOpenExisting),
                    onCreateElsewhere: () => _runOnce(_startCreateElsewhere),
                  ),
                );
                if (!wide) {
                  return Center(child: card);
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: Center(child: card)),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 300,
                      child: _RecentCasesCard(
                        entries: _recentCases,
                        missing: _missingRecent,
                        onRefresh: () => unawaited(_loadRecent()),
                        onOpen: (entry) => unawaited(_openRecent(entry)),
                        onRemove: (entry) async {
                          await RecentCases.remove(entry.caseDirectory);
                          await _loadRecent();
                        },
                      ),
                    ),
                  ],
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
              messageKey: _noticeIsError ? const Key('start-error') : null,
              onDismiss: () => setState(() {
                _notice = null;
                _noticeDetail = null;
              }),
              autoDismiss: _noticeIsError
                  ? null
                  : const Duration(seconds: 6),
            ),
          ],
          if (state.errorMessage != null) ...[
            const SizedBox(height: 12),
            NoticeBanner(
              kind: NoticeKind.error,
              message: state.errorMessage!,
              detail: state.errorDetail,
              messageKey: const Key('start-error'),
              onDismiss: state.dismissError,
            ),
          ],
        ],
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
    required this.showRecentButton,
    required this.onOpenRecent,
    required this.onPaperChanged,
    required this.onPresetChanged,
    required this.onReadClipboard,
    required this.onCreateFolder,
    required this.onNext,
    required this.onOpenExisting,
    required this.onCreateElsewhere,
  });

  final String paper;
  final String preset;
  final bool busy;
  final EvaluationRequest? request;
  final EvaluationCase? evaluationCase;
  final bool showRecentButton;
  final VoidCallback onOpenRecent;
  final ValueChanged<String> onPaperChanged;
  final ValueChanged<String> onPresetChanged;
  final VoidCallback onReadClipboard;
  final VoidCallback onCreateFolder;
  final VoidCallback onNext;
  final VoidCallback onOpenExisting;
  final VoidCallback onCreateElsewhere;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prepared = evaluationCase != null;
    final presetLabels = {
      'horizontal-1': l10n.presetSingle,
      'horizontal-2': l10n.presetHorizontal2,
      'horizontal-3': l10n.presetHorizontal3,
      'grid-2x2': l10n.presetGrid,
      'overall-zoom': l10n.presetZoom,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showRecentButton) ...[
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('start-recent-open'),
                  onPressed: busy ? null : onOpenRecent,
                  icon: const Icon(Icons.history, size: 18),
                  label: Text(l10n.startRecentOpen),
                ),
              ),
            ],
            Text(
              l10n.startHeadline,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              l10n.startSubtitle,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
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
                        for (final id in [
                          'horizontal-1',
                          'horizontal-2',
                          'horizontal-3',
                          'grid-2x2',
                          'overall-zoom',
                        ])
                          _StartPresetCard(
                            key: Key('start-preset:$id'),
                            presetId: id,
                            label: presetLabels[id] ?? id,
                            selected: preset == id,
                            onTap: () => onPresetChanged(id),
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
                  onPressed: busy ? null : onOpenExisting,
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: Text(l10n.startOpenExisting),
                ),
                if (request != null && !prepared)
                  OutlinedButton.icon(
                    key: const Key('start-choose-root'),
                    onPressed: busy ? null : onCreateElsewhere,
                    icon: const Icon(Icons.drive_file_move_outline, size: 18),
                    label: Text(l10n.startCreateElsewhere),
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

class _StartPresetCard extends StatelessWidget {
  const _StartPresetCard({
    super.key,
    required this.presetId,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String presetId;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PresetThumbnail(
                presetId: presetId,
                selected: selected,
                size: 44,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentCasesCard extends StatelessWidget {
  const _RecentCasesCard({
    required this.entries,
    required this.missing,
    required this.onOpen,
    required this.onRemove,
    required this.onRefresh,
  });

  final List<RecentCase> entries;
  final Set<String> missing;
  final VoidCallback onRefresh;
  final ValueChanged<RecentCase> onOpen;
  final ValueChanged<RecentCase> onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Card(
      key: const Key('start-recent'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.startRecentTitle,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (entries.isNotEmpty)
                  IconButton(
                    key: const Key('start-recent-refresh'),
                    tooltip:
                        Localizations.localeOf(context).languageCode == 'en'
                        ? 'Refresh recent cases'
                        : '最近の案件を再読み込み',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: onRefresh,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _RecentCaseList(
                entries: entries,
                missing: missing,
                onOpen: onOpen,
                onRemove: onRemove,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecentCaseList extends StatelessWidget {
  const _RecentCaseList({
    required this.entries,
    required this.missing,
    required this.onOpen,
    required this.onRemove,
  });

  final List<RecentCase> entries;
  final Set<String> missing;
  final ValueChanged<RecentCase> onOpen;
  final ValueChanged<RecentCase> onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (entries.isEmpty) {
      return Center(
        child: Text(
          l10n.startRecentOpen,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final entry = entries[index];
        final isMissing = missing.contains(entry.caseDirectory);
        final opened = entry.openedAt.toLocal();
        String two(int value) => value.toString().padLeft(2, '0');
        final date =
            '${opened.year}/${two(opened.month)}/${two(opened.day)} '
            '${two(opened.hour)}:${two(opened.minute)}';
        final subtitle =
            '${entry.accountName} · ${entry.projectNo}\n$date';
        return ListTile(
          enabled: !isMissing,
          title: Text(
            entry.projectName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Tooltip(
            message: entry.caseDirectory,
            child: Text(
              isMissing ? l10n.startRecentMissing : subtitle,
              style: TextStyle(
                fontSize: AppTheme.badgeSize,
                color: isMissing
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
            ),
          ),
          onTap: isMissing ? null : () => onOpen(entry),
          trailing: IconButton(
            tooltip: l10n.startRecentRemove,
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => onRemove(entry),
          ),
        );
      },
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

enum _ExistingFolderAction { overwrite, reuse }
