import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show pickFolder, pickPptxFile, pythonExecutableNearLayout, reportSession;

/// 案件フォルダの作成先と、縦横テンプレート・部品図・色の既定を変える。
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
  late final TextEditingController _svgListSite = TextEditingController(
    text: AppSettings.instance.defaults.svgListSite,
  );
  late final TextEditingController _svgListId = TextEditingController(
    text: AppSettings.instance.defaults.svgListId,
  );
  late final TextEditingController _dimColor = TextEditingController(
    text: AppSettings.instance.defaults.dimColorOrDefault,
  );
  late final TextEditingController _axisColor = TextEditingController(
    text: AppSettings.instance.defaults.axisColorOrDefault,
  );
  late final TextEditingController _lightLabelColor = TextEditingController(
    text: AppSettings.instance.defaults.lightLabelColorOrDefault,
  );
  late String _svgSource = AppSettings.instance.defaults.usesOnlineSvg
      ? svgSourceOnline
      : svgSourceOffline;
  String? _error;
  String? _syncNote;
  bool _syncing = false;

  @override
  void dispose() {
    _caseRoot.dispose();
    _masterFolder.dispose();
    _landscape.dispose();
    _portrait.dispose();
    _svgRoot.dispose();
    _svgListSite.dispose();
    _svgListId.dispose();
    _dimColor.dispose();
    _axisColor.dispose();
    _lightLabelColor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final online = _svgSource == svgSourceOnline;
    final screenWidth = MediaQuery.sizeOf(context).width;
    // 長いパスでも途中が潰れないよう、画面の大半を使う。
    final dialogWidth = (screenWidth * 0.92).clamp(560.0, 960.0);
    return AlertDialog(
      title: Text(l10n.settingsTitle),
      content: SizedBox(
        width: dialogWidth,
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
              Text(l10n.settingsSvgSource, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: svgSourceOnline,
                    label: Text(l10n.settingsSvgOnline),
                  ),
                  ButtonSegment(
                    value: svgSourceOffline,
                    label: Text(l10n.settingsSvgOffline),
                  ),
                ],
                selected: {_svgSource},
                onSelectionChanged: (next) {
                  if (next.isEmpty) return;
                  setState(() => _svgSource = next.first);
                },
              ),
              const SizedBox(height: 12),
              if (online) ...[
                Text(l10n.settingsSvgListHint, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                _TextField(
                  label: l10n.settingsSvgListSite,
                  hint: defaultSvgListSite,
                  controller: _svgListSite,
                ),
                _TextField(
                  label: l10n.settingsSvgListId,
                  hint: defaultSvgListId,
                  controller: _svgListId,
                ),
                _PathField(
                  label: l10n.settingsSvgCache,
                  hint: '${l10n.settingsSvgCacheHint}\n${defaultOnlineSvgCache()}',
                  controller: _svgRoot,
                  onBrowse: () => _browseFolder(_svgRoot),
                  onReset: () => _svgRoot.clear(),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    key: const Key('settings-sync-list'),
                    onPressed: _syncing ? null : () => _syncList(),
                    child: Text(_syncing ? l10n.settingsSvgSyncing : l10n.settingsSvgSync),
                  ),
                ),
                if (_syncNote != null) ...[
                  const SizedBox(height: 6),
                  Text(_syncNote!, style: Theme.of(context).textTheme.bodySmall),
                ],
              ] else
                _PathField(
                  label: l10n.settingsSvgRoot,
                  hint: l10n.settingsSvgRootHint,
                  controller: _svgRoot,
                  onBrowse: () => _browseFolder(_svgRoot),
                  onReset: () => _svgRoot.clear(),
                ),
              const SizedBox(height: 8),
              Text(l10n.settingsLayoutColors, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(l10n.settingsLayoutColorsHint, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              _ColorField(label: l10n.settingsDimColor, controller: _dimColor),
              _ColorField(label: l10n.settingsAxisColor, controller: _axisColor),
              _ColorField(label: l10n.settingsLightLabelColor, controller: _lightLabelColor),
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

  String _resolvedSvgRoot() {
    final text = _svgRoot.text.trim();
    if (text.isNotEmpty) return text;
    if (_svgSource == svgSourceOnline) return defaultOnlineSvgCache();
    return '';
  }

  Future<void> _syncList() async {
    final l10n = AppLocalizations.of(context);
    final out = _resolvedSvgRoot();
    if (out.isEmpty) {
      setState(() => _error = l10n.settingsPathMissing);
      return;
    }
    setState(() {
      _syncing = true;
      _error = null;
      _syncNote = null;
    });
    try {
      await Directory(out).create(recursive: true);
      final python = pythonExecutableNearLayout(
            '${Directory.current.path}${Platform.pathSeparator}layout.json',
          ) ??
          'python';
      final site = _svgListSite.text.trim().isEmpty
          ? defaultSvgListSite
          : _svgListSite.text.trim();
      final listId = _svgListId.text.trim().isEmpty
          ? defaultSvgListId
          : _svgListId.text.trim();
      final result = await reportSession.run(python, [
        'sync-svg-list',
        '--out',
        out,
        '--site',
        site,
        '--list-id',
        listId,
      ]);
      if (!mounted) return;
      final note = result.stdout.toString().trim().isNotEmpty
          ? result.stdout.toString().trim().split('\n').last
          : result.stderr.toString().trim();
      setState(() {
        _syncing = false;
        if (result.exitCode != 0) {
          _error = note.isEmpty ? l10n.settingsSvgSyncFailed : note;
        } else {
          _syncNote = note.isEmpty ? l10n.settingsSvgSyncDone : note;
          if (_svgRoot.text.trim().isEmpty) _svgRoot.text = out;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _error = error.toString();
      });
    }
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
    if (_svgSource == svgSourceOffline &&
        svgRoot.isNotEmpty &&
        !Directory(svgRoot).existsSync()) {
      setState(() => _error = l10n.settingsPathMissing);
      return;
    }
    for (final color in [_dimColor.text, _axisColor.text, _lightLabelColor.text]) {
      if (!_looksLikeHex(color)) {
        setState(() => _error = l10n.settingsColorInvalid);
        return;
      }
    }
    try {
      await AppSettings.instance.save(
        ReportDefaults(
          caseRoot: caseRoot,
          masterFolder: master,
          landscapePptx: landscape,
          portraitPptx: portrait,
          svgRoot: svgRoot,
          svgSource: _svgSource,
          svgListSite: _svgListSite.text.trim(),
          svgListId: _svgListId.text.trim(),
          dimColor: _dimColor.text.trim(),
          axisColor: _axisColor.text.trim(),
          lightLabelColor: _lightLabelColor.text.trim(),
        ),
      );
    } on IOException catch (exc) {
      if (mounted) setState(() => _error = exc.toString());
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  bool _looksLikeHex(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return true;
    return RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(text);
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
          TextField(
            controller: controller,
            minLines: 1,
            maxLines: 3,
            autocorrect: false,
            enableSuggestions: false,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFamilyFallback: const ['Consolas', 'Courier New', 'monospace'],
                ),
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              hintText: l10n.settingsUseDefault,
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.end,
            children: [
              TextButton(onPressed: onReset, child: Text(l10n.settingsUseDefault)),
              OutlinedButton(
                onPressed: onBrowse,
                child: Text(l10n.settingsBrowse),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TextField extends StatelessWidget {
  const _TextField({
    required this.label,
    required this.hint,
    required this.controller,
  });

  final String label;
  final String hint;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            minLines: 1,
            maxLines: 2,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              isDense: true,
              border: const OutlineInputBorder(),
              hintText: hint,
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorField extends StatelessWidget {
  const _ColorField({required this.label, required this.controller});

  final String label;
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    Color? swatch;
    final text = controller.text.trim();
    if (RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(text)) {
      swatch = Color(int.parse('FF${text.substring(1)}', radix: 16));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          if (swatch != null) ...[
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: swatch,
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 8),
          ],
          SizedBox(
            width: 160,
            child: Text(label, style: Theme.of(context).textTheme.labelLarge),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                hintText: '#RRGGBB',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
