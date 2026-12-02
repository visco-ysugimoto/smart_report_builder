import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show pickFolder, pythonExecutableNearLayout;
import 'package:smart_report_preview/screens/camera_layout_screen.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/workflow_guide.dart';

/// カメラレイアウトのタブ。スライドへ書いたあと、結果レイアウトの編集へ進む。
class CameraStepScreen extends StatefulWidget {
  const CameraStepScreen({super.key});

  @override
  State<CameraStepScreen> createState() => _CameraStepScreenState();
}

class _CameraStepScreenState extends State<CameraStepScreen> {
  String? _svgRoot;
  bool _askedSvg = false;
  bool _openingEditor = false;
  bool _activated = false;
  bool _loadFailed = false;
  int _loadGeneration = 0;
  WorkflowStep? _seenStep;
  String? _heldDirectory;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _svgRoot ??= AppSettings.instance.defaults.svgRootOrNull;
    final state = AppScope.stateOf(context);
    final step = state.step;
    final directory = state.evaluationCase?.reportDirectory;
    final enteredCamera =
        step == WorkflowStep.camera && _seenStep != WorkflowStep.camera;
    _seenStep = step;
    // フォルダを作った直後のひな形は、まだ「PPT機器リスト」が無いことがある。
    // カメラタブを開くまで読まず、失敗したあとに開き直したら読み直す。
    if (directory != _heldDirectory && step != WorkflowStep.camera) {
      _activated = false;
      _loadFailed = false;
      _heldDirectory = null;
    }
    if (step == WorkflowStep.camera && directory != null) {
      if (_heldDirectory != directory) {
        _heldDirectory = directory;
        _loadGeneration = 0;
        _loadFailed = false;
      } else if (enteredCamera && _loadFailed) {
        _loadFailed = false;
        _loadGeneration++;
      }
      _activated = true;
      final defaults = AppSettings.instance.defaults;
      if (_svgRoot == null && !_askedSvg) {
        _askedSvg = true;
        if (defaults.usesOnlineSvg) {
          final cache = defaults.svgRootOrNull ?? defaultOnlineSvgCache();
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            await Directory(cache).create(recursive: true);
            if (!mounted) return;
            setState(() => _svgRoot = cache);
          });
        } else {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _chooseSvgRoot();
          });
        }
      }
    }
  }

  Future<void> _chooseSvgRoot() async {
    final l10n = AppLocalizations.of(context);
    final go = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.layoutSvgTitle),
          content: Text(l10n.layoutSvgBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.settingsBrowse),
            ),
          ],
        );
      },
    );
    if (go != true || !mounted) return;
    final picked = await pickFolder();
    if (picked == null || !mounted) return;
    try {
      await AppSettings.instance.save(
        AppSettings.instance.defaults.copyWith(
          svgRoot: picked,
          svgSource: svgSourceOffline,
        ),
      );
    } on IOException catch (exc) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(exc.toString())));
      return;
    }
    if (mounted) setState(() => _svgRoot = picked);
  }

  Future<void> _continueToImaging() async {
    if (_openingEditor) return;
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    if (state.hasOpenProject) {
      state.setStep(WorkflowStep.master);
      return;
    }
    setState(() => _openingEditor = true);
    try {
      await service.openEvaluationEditor();
    } finally {
      if (mounted) setState(() => _openingEditor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final l10n = AppLocalizations.of(context);
    final evaluation = state.evaluationCase;
    final svgRoot = _svgRoot;
    if (state.step != WorkflowStep.camera && !_activated) {
      return const SizedBox.shrink();
    }
    if (evaluation == null) {
      return WorkflowPage(
        step: WorkflowStep.camera,
        child: Center(child: Text(l10n.cameraMissing)),
      );
    }
    if (svgRoot == null) {
      return WorkflowPage(
        step: WorkflowStep.camera,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.layoutSvgMissing),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _chooseSvgRoot,
                child: Text(l10n.settingsBrowse),
              ),
            ],
          ),
        ),
      );
    }
    return WorkflowPage(
      step: WorkflowStep.camera,
      child: _CameraLayoutHost(
        key: ValueKey('${evaluation.reportDirectory}|$svgRoot|$_loadGeneration'),
        evaluation: evaluation,
        svgRoot: svgRoot,
        canContinue: state.canOpen(WorkflowStep.master),
        continuing: _openingEditor || state.busy,
        onWritten: () => state.reach(WorkflowStep.master),
        onContinue: _continueToImaging,
        onLoaded: () => _loadFailed = false,
        onLoadFailed: () => _loadFailed = true,
      ),
    );
  }
}

class _CameraLayoutHost extends StatefulWidget {
  const _CameraLayoutHost({
    super.key,
    required this.evaluation,
    required this.svgRoot,
    required this.canContinue,
    required this.continuing,
    required this.onWritten,
    required this.onContinue,
    required this.onLoaded,
    required this.onLoadFailed,
  });

  final EvaluationCase evaluation;
  final String svgRoot;
  final bool canContinue;
  final bool continuing;
  final VoidCallback onWritten;
  final Future<void> Function() onContinue;
  final VoidCallback onLoaded;
  final VoidCallback onLoadFailed;

  @override
  State<_CameraLayoutHost> createState() => _CameraLayoutHostState();
}

class _CameraLayoutHostState extends State<_CameraLayoutHost> {
  String? _xlsm;
  String? _reportPath;
  String? _python;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final evaluation = widget.evaluation;
    final reportName =
        evaluation.reportName ?? evaluation.request.reportNameFor(DateTime.now());
    final xlsm = await findEquipmentXlsm(
      reportDirectory: evaluation.reportDirectory,
      reportName: reportName,
    );
    final reportPath =
        '${evaluation.reportDirectory}${Platform.pathSeparator}$reportName.pptx';
    final python = pythonExecutableNearLayout(
      '${evaluation.reportDirectory}${Platform.pathSeparator}layout.json',
    );
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    if (xlsm == null) {
      setState(() {
        _loading = false;
        _error = l10n.equipmentXlsmMissing;
      });
      widget.onLoadFailed();
      return;
    }
    if (!await File(reportPath).exists()) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = l10n.evalReportFileMissing;
      });
      widget.onLoadFailed();
      return;
    }
    if (python == null) {
      setState(() {
        _loading = false;
        _error = l10n.missingVenv;
      });
      widget.onLoadFailed();
      return;
    }
    setState(() {
      _xlsm = xlsm;
      _reportPath = reportPath;
      _python = python;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Center(child: Text(AppLocalizations.of(context).layoutLoading));
    }
    final error = _error;
    if (error != null || _xlsm == null || _reportPath == null || _python == null) {
      final l10n = AppLocalizations.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error ?? l10n.cameraMissing),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _prepare();
              },
              child: Text(l10n.layoutReload),
            ),
          ],
        ),
      );
    }
    return CameraLayoutScreen(
      reportDirectory: widget.evaluation.reportDirectory,
      reportPath: _reportPath!,
      xlsmPath: _xlsm!,
      svgRoot: widget.svgRoot,
      pythonExecutable: _python!,
      embedded: true,
      canContinue: widget.canContinue,
      continuing: widget.continuing,
      onWritten: widget.onWritten,
      onContinue: widget.onContinue,
      onLoaded: widget.onLoaded,
      onLoadFailed: widget.onLoadFailed,
    );
  }
}
