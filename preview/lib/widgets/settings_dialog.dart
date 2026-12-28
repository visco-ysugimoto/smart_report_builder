import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/theme/app_appearance.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show pickFolder, pickPptxFile, pythonExecutableNearLayout;
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/svg_list_update.dart';
import 'package:smart_report_preview/widgets/color_choice_field.dart';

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
    text: AppSettings.instance.defaults.svgListSiteOrDefault,
  );
  late final TextEditingController _svgListId = TextEditingController(
    text: AppSettings.instance.defaults.svgListIdOrDefault,
  );
  late final TextEditingController _svgListClientId = TextEditingController(
    text: AppSettings.instance.defaults.svgListClientId,
  );
  late String _svgListAuthMode =
      AppSettings.instance.defaults.svgListAuthModeOrDefault;
  late String _dimColor = AppSettings.instance.defaults.dimColorOrDefault;
  late String _axisColor = AppSettings.instance.defaults.axisColorOrDefault;
  late String _lightLabelColor =
      AppSettings.instance.defaults.lightLabelColorOrDefault;
  late String _svgSource = AppSettings.instance.defaults.usesOnlineSvg
      ? svgSourceOnline
      : svgSourceOffline;
  String? _error;
  String? _syncNote;
  bool _syncing = false;
  int? _syncPercent;
  Timer? _progressTimer;

  @override
  void dispose() {
    _progressTimer?.cancel();
    _caseRoot.dispose();
    _masterFolder.dispose();
    _landscape.dispose();
    _portrait.dispose();
    _svgRoot.dispose();
    _svgListSite.dispose();
    _svgListId.dispose();
    _svgListClientId.dispose();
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
              Text(l10n.appearanceTitle, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(l10n.appearanceHint, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              SegmentedButton<AppAppearanceMode>(
                key: const Key('settings-appearance'),
                segments: [
                  ButtonSegment(
                    value: AppAppearanceMode.system,
                    label: Text(l10n.appearanceSystem),
                  ),
                  ButtonSegment(
                    value: AppAppearanceMode.light,
                    label: Text(l10n.appearanceLight),
                  ),
                  ButtonSegment(
                    value: AppAppearanceMode.dark,
                    label: Text(l10n.appearanceDark),
                  ),
                ],
                selected: {AppAppearance.instance.mode},
                onSelectionChanged: (next) {
                  if (next.isEmpty) return;
                  AppAppearance.instance.use(next.first);
                  setState(() {});
                },
              ),
              const SizedBox(height: 16),
              _PathField(
                label: l10n.settingsCaseRoot,
                hint:
                    '${l10n.settingsCaseRootHint}\n${defaultEvaluationRoot()}',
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
                  hint: l10n.settingsSvgListSiteHint,
                  controller: _svgListSite,
                ),
                _TextField(
                  label: l10n.settingsSvgListId,
                  hint: l10n.settingsSvgListIdHint,
                  controller: _svgListId,
                ),
                Text(l10n.settingsSvgAuthMode, style: Theme.of(context).textTheme.titleSmall),
                RadioListTile<String>(
                  key: const Key('settings-auth-weblogin'),
                  value: svgAuthModeWebLogin,
                  groupValue: _svgListAuthMode,
                  title: Text(l10n.settingsSvgAuthWebLogin),
                  subtitle: Text(l10n.settingsSvgAuthWebLoginHint),
                  onChanged: _syncing
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() => _svgListAuthMode = value);
                        },
                ),
                RadioListTile<String>(
                  key: const Key('settings-auth-interactive'),
                  value: svgAuthModeInteractive,
                  groupValue: _svgListAuthMode,
                  title: Text(l10n.settingsSvgAuthInteractive),
                  subtitle: Text(l10n.settingsSvgAuthInteractiveHint),
                  onChanged: _syncing
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() => _svgListAuthMode = value);
                        },
                ),
                if (_svgListAuthMode == svgAuthModeInteractive)
                  _TextField(
                    label: l10n.settingsSvgClientId,
                    hint: l10n.settingsSvgClientIdHint,
                    controller: _svgListClientId,
                  ),
                _PathField(
                  label: l10n.settingsSvgCache,
                  hint:
                      '${l10n.settingsSvgCacheHint}\n${defaultOnlineSvgCache()}',
                  controller: _svgRoot,
                  onBrowse: () => _browseFolder(_svgRoot),
                  onReset: () => _svgRoot.clear(),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    key: const Key('settings-sync-list'),
                    onPressed: _syncing ? null : () => _updateList(),
                    child: Text(_syncing ? l10n.settingsSvgSyncing : l10n.settingsSvgSync),
                  ),
                ),
                if (_syncing) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: _syncPercent == null ? null : _syncPercent! / 100,
                  ),
                ],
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
              LayoutColorField(
                label: l10n.settingsDimColor,
                value: _dimColor,
                defaultValue: defaultDimColor,
                onChanged: (next) => setState(() => _dimColor = next),
              ),
              LayoutColorField(
                label: l10n.settingsAxisColor,
                value: _axisColor,
                defaultValue: defaultAxisColor,
                onChanged: (next) => setState(() => _axisColor = next),
              ),
              LayoutColorField(
                label: l10n.settingsLightLabelColor,
                value: _lightLabelColor,
                defaultValue: defaultLightLabelColor,
                onChanged: (next) => setState(() => _lightLabelColor = next),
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

  String _resolvedSvgRoot() {
    final text = _svgRoot.text.trim();
    if (text.isNotEmpty) return text;
    if (_svgSource == svgSourceOnline) return defaultOnlineSvgCache();
    return '';
  }

  ({String site, String listId, String clientId, String authMode})?
  _resolvedListIds(AppLocalizations l10n) {
    final site = _svgListSite.text.trim().isEmpty
        ? defaultSvgListSite
        : _svgListSite.text.trim();
    final listId = _svgListId.text.trim().isEmpty
        ? defaultSvgListId
        : _svgListId.text.trim();
    final clientId = normalizeClientId(_svgListClientId.text);
    final authMode = normalizeSvgAuthMode(_svgListAuthMode);
    if (site.isEmpty || listId.isEmpty) {
      setState(() {
        _syncing = false;
        _error = l10n.settingsSvgListRequired;
      });
      return null;
    }
    if (authMode == svgAuthModeInteractive && !isUsableSvgClientId(clientId)) {
      setState(() {
        _syncing = false;
        _error = l10n.settingsSvgClientIdRequired;
      });
      return null;
    }
    return (site: site, listId: listId, clientId: clientId, authMode: authMode);
  }

  String _syncErrorText(AppLocalizations l10n, SvgListDiff? diff) {
    switch (diff?.error) {
      case 'client_id_required':
        return l10n.settingsSvgClientIdRequired;
      case 'use_weblogin':
        return l10n.settingsSvgUseWebLogin;
      case 'pnp_missing':
        return l10n.settingsSvgPnpMissing;
      case 'pnp_weblogin_unavailable':
        return l10n.settingsSvgPnpWebLoginUnavailable;
      case 'download_failed':
      case 'swap_failed':
        final message = diff?.message?.trim() ?? '';
        return message.isNotEmpty ? message : l10n.settingsSvgSyncFailed;
      case 'auth_or_connect':
        final message = diff?.message?.trim() ?? '';
        if (message.toLowerCase().contains('canceled')) {
          return l10n.settingsSvgSignInFailed;
        }
        return message.isNotEmpty ? message : l10n.settingsSvgSyncFailed;
      default:
        final message = diff?.message?.trim() ?? '';
        return message.isNotEmpty ? message : l10n.settingsSvgSyncFailed;
    }
  }

  Future<void> _updateList() async {
    final l10n = AppLocalizations.of(context);
    final out = _resolvedSvgRoot();
    if (out.isEmpty) {
      setState(() => _error = l10n.settingsPathMissing);
      return;
    }
    final ids = _resolvedListIds(l10n);
    if (ids == null) return;
    setState(() {
      _syncing = true;
      _error = null;
      _syncNote = l10n.settingsSvgChecking;
    });
    try {
      final diff = await checkSvgListUpdates(
        cacheDir: out,
        site: ids.site,
        listId: ids.listId,
        clientId: ids.clientId,
        authMode: ids.authMode,
      );
      if (!mounted) return;
      if (diff == null || !diff.ok) {
        setState(() {
          _syncing = false;
          _error = _syncErrorText(l10n, diff);
          _syncNote = null;
        });
        return;
      }
      if (!diff.hasUpdates) {
        setState(() {
          _syncing = false;
          _syncNote = l10n.settingsSvgUpdateNone;
        });
        _clearBadge();
        return;
      }
      setState(() => _syncNote = null);
      final approved = await _confirmDiff(diff);
      if (!mounted) return;
      if (approved != true) {
        setState(() => _syncing = false);
        return;
      }
      await _applySync(
        out: out,
        site: ids.site,
        listId: ids.listId,
        clientId: ids.clientId,
        authMode: ids.authMode,
        approvedRemoved: diff.removed,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _error = error.toString();
        _syncNote = null;
      });
    }
  }

  Future<bool?> _confirmDiff(SvgListDiff diff) {
    final l10n = AppLocalizations.of(context);
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const Key('settings-svg-diff-dialog'),
          title: Text(l10n.settingsSvgUpdateTitle),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.settingsSvgUpdateBody),
                  const SizedBox(height: 12),
                  _DiffSection(
                    title: l10n.settingsSvgAdded(diff.added.length),
                    paths: diff.added,
                    moreLabel: l10n.settingsSvgMoreItems,
                  ),
                  _DiffSection(
                    title: l10n.settingsSvgChanged(diff.changed.length),
                    paths: diff.changed,
                    moreLabel: l10n.settingsSvgMoreItems,
                  ),
                  _DiffSection(
                    title: l10n.settingsSvgRemoved(diff.removed.length),
                    paths: diff.removed,
                    moreLabel: l10n.settingsSvgMoreItems,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('settings-svg-diff-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.settingsSvgUpdateConfirm),
            ),
          ],
        );
      },
    );
  }

  Future<void> _applySync({
    required String out,
    required String site,
    required String listId,
    required String clientId,
    required String authMode,
    required List<String> approvedRemoved,
  }) async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _syncing = true;
      _syncPercent = null;
      _error = null;
      _syncNote = l10n.settingsSvgSyncing;
    });
    _startProgressWatch(out);
    try {
      await Directory(out).create(recursive: true);
      final approvedFile = File(
        '$out${Platform.pathSeparator}approved_removed.json',
      );
      await approvedFile.writeAsString(jsonEncode(approvedRemoved));
      final python = pythonExecutableNearLayout(
            '${Directory.current.path}${Platform.pathSeparator}layout.json',
          ) ??
          'python';
      // 編集セッション経由だと 3 分でタイムアウトし「編集処理が応答しません」になる。
      final result = await Process.run(
        python,
        [
          '-m',
          'smart_report_builder.roi_edit',
          'sync-svg-list',
          '--out',
          out,
          '--site',
          site,
          '--list-id',
          listId,
          '--client-id',
          clientId,
          '--auth-mode',
          authMode,
          '--approved-removed-json',
          approvedFile.path,
        ],
        workingDirectory: Directory.current.path,
        environment: const {
          'PYTHONIOENCODING': 'utf-8',
          'PYTHONUTF8': '1',
        },
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(const Duration(minutes: 60));
      _stopProgressWatch();
      if (!mounted) return;
      final note = result.stdout.toString().trim().isNotEmpty
          ? result.stdout.toString().trim().split('\n').last
          : result.stderr.toString().trim();
      setState(() {
        _syncing = false;
        _syncPercent = null;
        if (result.exitCode != 0) {
          _error = note.isEmpty ? l10n.settingsSvgSyncFailed : note;
          _syncNote = null;
        } else {
          _syncNote = note.isEmpty ? l10n.settingsSvgSyncDone : note;
          if (_svgRoot.text.trim().isEmpty) _svgRoot.text = out;
          _clearBadge();
        }
      });
    } catch (error) {
      _stopProgressWatch();
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncPercent = null;
        _error = error.toString();
        _syncNote = null;
      });
    }
  }

  String _progressFilePath(String out) {
    final directory = Directory(out);
    final parent = directory.parent.path;
    final leaf = directory.path
        .split(Platform.pathSeparator)
        .where((part) => part.isNotEmpty)
        .last;
    return '$parent${Platform.pathSeparator}$leaf.progress.json';
  }

  void _startProgressWatch(String out) {
    _progressTimer?.cancel();
    final file = File(_progressFilePath(out));
    if (file.existsSync()) file.deleteSync();
    final l10n = AppLocalizations.of(context);
    _progressTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted || !_syncing) return;
      try {
        if (!file.existsSync()) return;
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map) return;
        final percent = decoded['percent'];
        final done = decoded['done'];
        final total = decoded['total'];
        final phase = decoded['phase'];
        if (percent is! int || done is! int || total is! int || total <= 0) {
          return;
        }
        final note = phase == 'prepare'
            ? l10n.settingsSvgSyncProgressPrepare(percent, done, total)
            : l10n.settingsSvgSyncProgressDownload(percent, done, total);
        if (note == _syncNote && percent == _syncPercent) return;
        setState(() {
          _syncPercent = percent;
          _syncNote = note;
        });
      } catch (_) {}
    });
  }

  void _stopProgressWatch() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  void _clearBadge() {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    scope?.notifier?.setSvgListHasUpdates(false);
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
    for (final color in [_dimColor, _axisColor, _lightLabelColor]) {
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
          svgListClientId: _svgListClientId.text.trim(),
          svgListAuthMode: _svgListAuthMode,
          dimColor: _dimColor.trim(),
          axisColor: _axisColor.trim(),
          lightLabelColor: _lightLabelColor.trim(),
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

class _DiffSection extends StatelessWidget {
  const _DiffSection({
    required this.title,
    required this.paths,
    required this.moreLabel,
  });

  final String title;
  final List<String> paths;
  final String Function(int count) moreLabel;

  @override
  Widget build(BuildContext context) {
    if (paths.isEmpty) return const SizedBox.shrink();
    const previewLimit = 8;
    final shown = paths.take(previewLimit).toList();
    final rest = paths.length - shown.length;
    final style = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          for (final path in shown) Text('• $path', style: style),
          if (rest > 0) Text(moreLabel(rest), style: style),
        ],
      ),
    );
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
