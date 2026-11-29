import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart' show pickFolder, pickPptxFile;

/// 案件フォルダの作成先と、縦横テンプレートの既定を変える。
Future<void> showReportSettingsDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => const _SettingsDialog(),
  );
}

class _SettingsDialog extends StatefulWidget {
  const _SettingsDialog();

  @override
  State<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<_SettingsDialog> {
  late final TextEditingController _caseRoot = TextEditingController(
    text: AppSettings.instance.defaults.caseRoot,
  );
  late final TextEditingController _masterFolder = TextEditingController(
    text: AppSettings.instance.defaults.masterFolder,
  );
  late final TextEditingController _landscape = TextEditingController(
    text: AppSettings.instance.defaults.landscapePptx,
  );
  late final TextEditingController _portrait = TextEditingController(
    text: AppSettings.instance.defaults.portraitPptx,
  );
  late final TextEditingController _svgRoot = TextEditingController(
    text: AppSettings.instance.defaults.svgRoot,
  );
  String? _error;

  @override
  void dispose() {
    _caseRoot.dispose();
    _masterFolder.dispose();
    _landscape.dispose();
    _portrait.dispose();
    _svgRoot.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.settingsTitle),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.settingsBody),
              const SizedBox(height: 16),
              _PathField(
                label: l10n.settingsCaseRoot,
                hint: '${l10n.settingsCaseRootHint}\n${defaultEvaluationRoot()}',
                controller: _caseRoot,
                onBrowse: () => _browseFolder(_caseRoot),
                onReset: () => _caseRoot.clear(),
              ),
              _PathField(
                label: l10n.settingsMasterFolder,
                hint: l10n.settingsMasterFolderHint,
                controller: _masterFolder,
                onBrowse: () => _browseFolder(_masterFolder),
                onReset: () => _masterFolder.clear(),
              ),
              _PathField(
                label: l10n.settingsLandscapePptx,
                hint: l10n.settingsTemplateHint,
                controller: _landscape,
                onBrowse: () => _browsePptx(_landscape),
                onReset: () => _landscape.clear(),
              ),
              _PathField(
                label: l10n.settingsPortraitPptx,
                hint: l10n.settingsTemplateHint,
                controller: _portrait,
                onBrowse: () => _browsePptx(_portrait),
                onReset: () => _portrait.clear(),
              ),
              _PathField(
                label: l10n.settingsSvgRoot,
                hint: l10n.settingsSvgRootHint,
                controller: _svgRoot,
                onBrowse: () => _browseFolder(_svgRoot),
                onReset: () => _svgRoot.clear(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  key: const Key('settings-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('settings-save'),
          onPressed: _save,
          child: Text(l10n.settingsSave),
        ),
      ],
    );
  }

  Future<void> _browseFolder(TextEditingController controller) async {
    final picked = await pickFolder(initialDirectory: _existingDir(controller.text));
    if (picked == null || !mounted) return;
    setState(() => controller.text = picked);
  }

  Future<void> _browsePptx(TextEditingController controller) async {
    final picked = await pickPptxFile(
      initialDirectory: _existingDir(File(controller.text).parent.path),
    );
    if (picked == null || !mounted) return;
    setState(() => controller.text = picked);
  }

  String? _existingDir(String path) {
    final text = path.trim();
    if (text.isEmpty) return null;
    final directory = Directory(text);
    if (directory.existsSync()) return directory.path;
    final parent = directory.parent;
    if (parent.existsSync()) return parent.path;
    return null;
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final caseRoot = _caseRoot.text.trim();
    final master = _masterFolder.text.trim();
    final landscape = _landscape.text.trim();
    final portrait = _portrait.text.trim();
    final svgRoot = _svgRoot.text.trim();
    if (caseRoot.isNotEmpty && !Directory(caseRoot).existsSync()) {
      setState(() => _error = l10n.settingsPathMissing);
      return;
    }
    if (master.isNotEmpty && !Directory(master).existsSync()) {
      setState(() => _error = l10n.settingsPathMissing);
      return;
    }
    if (landscape.isNotEmpty && !File(landscape).existsSync()) {
      setState(() => _error = l10n.settingsFileMissing);
      return;
    }
    if (portrait.isNotEmpty && !File(portrait).existsSync()) {
      setState(() => _error = l10n.settingsFileMissing);
      return;
    }
    if (svgRoot.isNotEmpty && !Directory(svgRoot).existsSync()) {
      setState(() => _error = l10n.settingsPathMissing);
      return;
    }
    await AppSettings.instance.save(
      ReportDefaults(
        caseRoot: caseRoot,
        masterFolder: master,
        landscapePptx: landscape,
        portraitPptx: portrait,
        svgRoot: svgRoot,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop();
  }
}

class _PathField extends StatelessWidget {
  const _PathField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.onBrowse,
    required this.onReset,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final VoidCallback onBrowse;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          Text(hint, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    isDense: true,
                    border: const OutlineInputBorder(),
                    hintText: l10n.settingsUseDefault,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: onBrowse,
                child: Text(l10n.settingsBrowse),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onReset, child: Text(l10n.settingsUseDefault)),
          ),
        ],
      ),
    );
  }
}
