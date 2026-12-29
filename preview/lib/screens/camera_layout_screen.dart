import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/optical_layout.dart';
import 'package:smart_report_preview/roi_persist.dart' show reportSession;
import 'package:smart_report_preview/widgets/disabled_reason.dart';
import 'package:smart_report_preview/widgets/notice_banner.dart';

/// 機器リストから作ったカメラレイアウトを直し、スライドへ書き込む。
class CameraLayoutScreen extends StatefulWidget {
  const CameraLayoutScreen({
    super.key,
    required this.reportDirectory,
    required this.reportPath,
    required this.xlsmPath,
    required this.svgRoot,
    required this.pythonExecutable,
    this.run,
    this.initialSpec,
    this.settings,
    this.embedded = false,
    this.canContinue = false,
    this.continuing = false,
    this.onWritten,
    this.onContinue,
    this.onLoaded,
    this.onLoadFailed,
  });

  final String reportDirectory;
  final String reportPath;
  final String xlsmPath;
  final String svgRoot;
  final String pythonExecutable;
  final OpticalRunner? run;

  /// テスト用。あるときはファイルを読まず、この仕様で開く。
  final OpticalSpec? initialSpec;

  /// テスト用。省略時は [AppSettings.instance]。
  final AppSettings? settings;

  /// タブの中に置くとき、独自の AppBar は出さない。
  final bool embedded;

  /// スライドへ書き込んだあと、次のタブへ進める。
  final bool canContinue;
  final bool continuing;
  final VoidCallback? onWritten;
  final Future<void> Function()? onContinue;
  final VoidCallback? onLoaded;
  final VoidCallback? onLoadFailed;

  @override
  State<CameraLayoutScreen> createState() => _CameraLayoutScreenState();
}

class _CameraLayoutScreenState extends State<CameraLayoutScreen> {
  OpticalSpec? _spec;
  String? _stageName;
  StagePreview? _preview;
  Uint8List? _previewImage;
  Future<void> _previewQueue = Future.value();
  Future<void> _saveQueue = Future.value();
  List<String> _readerNotes = [];
  List<FilledLayoutSlide> _filled = [];
  String? _error;
  bool _loading = true;
  bool _previewing = false;
  bool _writing = false;
  Timer? _debounce;
  int _previewToken = 0;
  String? _renderedPreviewKey;

  Future<String> _previewKey(OpticalSpec spec, String? stage) async {
    Future<String> stamp(String path) async {
      try {
        final stat = await File(path).stat();
        return '${stat.type}|${stat.size}|${stat.modified.microsecondsSinceEpoch}|${stat.changed.microsecondsSinceEpoch}';
      } on FileSystemException {
        return 'missing';
      }
    }

    final snapshot = spec.toJsonText();
    return [
      snapshot,
      stage,
      widget.reportPath,
      await stamp(widget.reportPath),
      widget.xlsmPath,
      await stamp(widget.xlsmPath),
      widget.svgRoot,
    ].join('\u0000');
  }

  final Map<String, TextEditingController> _fields = {};
  final TransformationController _previewTransform = TransformationController();
  String? _resolvedSpecPath;
  static const double _previewMinScale = 0.5;
  static const double _previewMaxScale = 8;
  static const double _previewZoomStep = 1.25;

  String get _specPath =>
      _resolvedSpecPath ?? opticalLayoutSpecPath(widget.reportDirectory);

  Future<String> _ensureSpecPath() async {
    final path = await resolveOpticalLayoutSpecPath(widget.reportDirectory);
    _resolvedSpecPath = path;
    return path;
  }

  AppSettings get _appSettings => widget.settings ?? AppSettings.instance;

  @override
  void initState() {
    super.initState();
    _appSettings.addListener(_onAppSettingsChanged);
    final initial = widget.initialSpec;
    if (initial != null) {
      _spec = initial;
      _stageName = initial.stages.isEmpty ? null : initial.stages.first.name;
      _loading = false;
      return;
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    _appSettings.removeListener(_onAppSettingsChanged);
    _debounce?.cancel();
    _previewTransform.dispose();
    _disposeFields();
    super.dispose();
  }

  /// 設定画面で色を保存したとき、開いている仕様へ書き、プレビューを作り直す。
  void _onAppSettingsChanged() {
    final spec = _spec;
    if (!mounted || spec == null || _appearanceMatches(spec)) return;
    _applyAppearance(spec);
    if (_loading || _writing || _invalidFields) return;
    unawaited(_saveAndPreview());
  }

  bool _appearanceMatches(OpticalSpec spec) {
    final next = _appSettings.defaults.layoutAppearance();
    if (spec.appearance.length != next.length) return false;
    return next.entries.every(
      (entry) => spec.appearance[entry.key] == entry.value,
    );
  }

  void _resetPreviewZoom() {
    _previewTransform.value = Matrix4.identity();
  }

  void _zoomPreview(double factor) {
    final matrix = _previewTransform.value.clone();
    final scale = matrix.getMaxScaleOnAxis();
    final next = (scale * factor).clamp(_previewMinScale, _previewMaxScale);
    if ((next - scale).abs() < 0.001) return;
    matrix.scaleByDouble(next / scale, next / scale, 1, 1);
    _previewTransform.value = matrix;
  }

  Future<OpticalCommandResult> _run(List<String> args) {
    final runner = widget.run;
    if (runner != null) return runner(args);
    return reportSession
        .run(widget.pythonExecutable, args)
        .then(
          (result) => OpticalCommandResult(
            result.exitCode,
            '${result.stdout}',
            '${result.stderr}',
          ),
        );
  }

  Future<void> _load() async {
    if (!_loading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final specPath = await _ensureSpecPath();
      final file = File(specPath);
      OpticalSpec spec;
      if (await file.exists() &&
          (await file.readAsString()).trim().isNotEmpty) {
        spec = OpticalSpec.fromJson(
          decodeCommandJson(await file.readAsString()),
        );
      } else {
        final result = await _run([
          'layout-spec',
          '--xlsm',
          widget.xlsmPath,
          '--svg-root',
          widget.svgRoot,
          '--out',
          specPath,
        ]);
        if (result.exitCode != 0) {
          if (!mounted) return;
          final l10n = AppLocalizations.of(context);
          throw OpticalLayoutException(
            result.stderr.trim().isEmpty
                ? l10n.layoutSpecFailed
                : result.stderr.trim(),
          );
        }
        _readerNotes = commandNotes(result.stderr);
        spec = OpticalSpec.fromJson(
          decodeCommandJson(await File(specPath).readAsString()),
        );
      }
      if (!mounted) return;
      _applyAppearance(spec);
      final stage = spec.stages.isEmpty ? null : spec.stages.first.name;
      setState(() {
        _spec = spec;
        _stageName = stage;
        _loading = false;
        _error = null;
      });
      widget.onLoaded?.call();
      if (stage != null) {
        await _persistSpec(spec);
        if (!mounted) return;
        await _refreshPreview();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is OpticalLayoutException
            ? error.message
            : error.toString();
      });
      widget.onLoadFailed?.call();
    }
  }

  Future<void> _reloadEquipment() async {
    final current = _spec;
    if (current == null || _writing || _invalidFields) return;
    final l10n = AppLocalizations.of(context);
    _debounce?.cancel();
    _applyFields();
    setState(() => _writing = true);
    Directory? temporary;
    try {
      await _persistSpec(current);
      temporary = await Directory.systemTemp.createTemp('srb-equipment-');
      final file = File('${temporary.path}${Platform.pathSeparator}spec.json');
      final result = await _run([
        'layout-spec',
        '--xlsm',
        widget.xlsmPath,
        '--svg-root',
        widget.svgRoot,
        '--out',
        file.path,
      ]);
      if (result.exitCode != 0) throw OpticalLayoutException(result.stderr);
      final equipment = OpticalSpec.fromJson(
        decodeCommandJson(await file.readAsString()),
      );
      if (!mounted) return;
      final before = current.equipmentLabels;
      final after = equipment.equipmentLabels;
      final changes = [
        for (final item in after.difference(before)) '+ $item',
        for (final item in before.difference(after)) '− $item',
      ];
      final apply = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.layoutReload),
          content: SingleChildScrollView(
            child: Text(
              changes.isEmpty ? l10n.equipmentUnchanged : changes.join('\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.layoutReload),
            ),
          ],
        ),
      );
      if (apply != true || !mounted) return;
      final merged = current.withEquipment(equipment);
      _applyAppearance(merged);
      await _persistSpec(merged);
      if (!mounted) return;
      final nextStage = merged.stageNamed(_stageName ?? '') == null
          ? merged.stages.firstOrNull?.name
          : _stageName;
      if (nextStage != _stageName) {
        _resetPreviewZoom();
      }
      setState(() {
        _spec = merged;
        _stageName = nextStage;
        _readerNotes = commandNotes(result.stderr);
        _preview = null;
        _previewImage = null;
        _filled = [];
        _syncStageFields();
      });
      await _refreshPreview();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _writing = false);
      if (temporary != null) await temporary.delete(recursive: true);
    }
  }

  void _disposeFields() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    _fields.clear();
  }

  TextEditingController _field(String key, String initial) {
    return _fields.putIfAbsent(key, () => TextEditingController(text: initial));
  }

  void _setField(String key, String text) {
    final controller = _fields[key];
    if (controller == null) {
      _fields[key] = TextEditingController(text: text);
      return;
    }
    if (controller.text != text) controller.text = text;
  }

  void _syncStageFields() {
    final spec = _spec;
    final name = _stageName;
    if (spec == null || name == null) return;
    final stage = spec.stageNamed(name);
    if (stage == null) return;
    _setField('work', formatOptionalNumber(stage.workWidthMm));
    _setField(
      'spacing',
      stage.params.isEmpty ? '' : formatOptionalNumber(stage.params.first),
    );
    final cameras = spec.camerasOf(name);
    for (var index = 0; index < cameras.length; index++) {
      final value = index < stage.params.length ? stage.params[index] : null;
      _setField('angle-$index', formatOptionalNumber(value));
      final camera = cameras[index];
      _setField('tilt-${camera.id}', formatOptionalNumber(camera.tiltDeg));
      _setField('wd-${camera.id}', formatOptionalNumber(camera.wdMm));
      _setField('x-${camera.id}', formatOptionalNumber(camera.offsetXMm));
      _setField('az-${camera.id}', formatOptionalNumber(camera.azimuthDeg));
      _setField('y-${camera.id}', formatOptionalNumber(camera.offsetYMm));
    }
    for (final light in spec.lightsOf(name)) {
      _setField('dist-${light.id}', formatOptionalNumber(light.distanceMm));
      _setField('lang-${light.id}', formatOptionalNumber(light.angleDeg));
      _setField('lx-${light.id}', formatOptionalNumber(light.xMm));
      _setField('ly-${light.id}', formatOptionalNumber(light.yMm));
      _setField('ltop-${light.id}', formatOptionalNumber(light.topAngleDeg));
    }
  }

  void _applyFields() {
    final spec = _spec;
    final name = _stageName;
    if (spec == null || name == null) return;
    final stage = spec.stageNamed(name);
    if (stage == null) return;
    stage.workWidthMm = parseOptionalNumber(_fields['work']?.text ?? '');
    if (stage.pattern == '並列') {
      stage.params = encodeSpacing(_fields['spacing']?.text ?? '');
    } else {
      final cameras = spec.camerasOf(name);
      stage.params = encodeStageAngles([
        for (var index = 0; index < cameras.length; index++)
          _fields['angle-$index']?.text ?? '',
      ], defaultAngles(stage.pattern, cameras.length));
    }
    for (final camera in spec.camerasOf(name)) {
      camera.tiltDeg = parseOptionalNumber(
        _fields['tilt-${camera.id}']?.text ?? '',
      );
      camera.wdMm = parseOptionalNumber(_fields['wd-${camera.id}']?.text ?? '');
      camera.offsetXMm = parseOptionalNumber(
        _fields['x-${camera.id}']?.text ?? '',
      );
      camera.azimuthDeg = parseOptionalNumber(
        _fields['az-${camera.id}']?.text ?? '',
      );
      camera.offsetYMm = parseOptionalNumber(
        _fields['y-${camera.id}']?.text ?? '',
      );
    }
    for (final light in spec.lightsOf(name)) {
      light.distanceMm = parseOptionalNumber(
        _fields['dist-${light.id}']?.text ?? '',
      );
      light.angleDeg = parseOptionalNumber(
        _fields['lang-${light.id}']?.text ?? '',
      );
      light.xMm = parseOptionalNumber(_fields['lx-${light.id}']?.text ?? '');
      light.yMm = parseOptionalNumber(_fields['ly-${light.id}']?.text ?? '');
      light.topAngleDeg = parseOptionalNumber(
        _fields['ltop-${light.id}']?.text ?? '',
      );
    }
  }

  bool get _invalidFields =>
      _fields.values.any((field) => invalidOpticalNumber(field.text));

  void _scheduleSave({bool immediate = false}) {
    _debounce?.cancel();
    ++_previewToken;
    setState(() => _previewing = false);
    if (_invalidFields) return;
    _applyFields();
    if (immediate) {
      unawaited(_saveAndPreview(reusePreviewToken: true));
      return;
    }
    // 連続入力だけを短くまとめ、選択操作はすぐに反映する。
    _debounce = Timer(const Duration(milliseconds: 120), () {
      unawaited(_saveAndPreview(reusePreviewToken: true));
    });
  }

  void _applyAppearance(OpticalSpec spec) {
    spec.applyAppearance(_appSettings.defaults.layoutAppearance());
  }

  Future<void> _persistSpec(OpticalSpec spec) {
    final snapshot = spec.toJsonText();
    final pending = _saveQueue.then((_) async {
      final path = await _ensureSpecPath();
      final file = File(path);
      final temporary = await file.parent.createTemp('.optical-');
      try {
        final staged = File(
          '${temporary.path}${Platform.pathSeparator}spec.json',
        );
        await staged.writeAsString(snapshot, flush: true);
        await staged.rename(file.path);
      } finally {
        if (await temporary.exists()) {
          await temporary.delete(recursive: true);
        }
      }
    });
    _saveQueue = pending.catchError((Object _) {});
    return pending;
  }

  Future<void> _saveAndPreview({
    bool propagateError = false,
    bool reusePreviewToken = false,
  }) async {
    final spec = _spec;
    if (spec == null || _invalidFields) return;
    _applyFields();
    _applyAppearance(spec);
    try {
      await _persistSpec(spec);
      if (!mounted) return;
      await _refreshPreview(
        propagateError: propagateError,
        reuseToken: reusePreviewToken,
      );
    } catch (error) {
      if (propagateError) rethrow;
      if (!mounted) return;
      setState(() => _error = error.toString());
    }
  }

  Future<void> _refreshPreview({
    bool propagateError = false,
    bool reuseToken = false,
  }) async {
    // _scheduleSave が上げた _previewToken を debounce 後に再利用し、
    // 古いキュー項目は createTemp / layout-preview の前に抜ける。
    final token = reuseToken ? _previewToken : ++_previewToken;
    final pending = _previewQueue.then((_) async {
      if (!mounted || token != _previewToken) return;
      await _renderPreview(token, propagateError);
    });
    _previewQueue = pending.catchError((Object _) {});
    await pending;
  }

  Future<void> _renderPreview(int token, bool propagateError) async {
    final l10n = AppLocalizations.of(context);
    final name = _stageName;
    if (name == null) return;
    setState(() => _previewing = true);
    Directory? temporary;
    _renderedPreviewKey = null;
    try {
      final spec = _spec;
      final key = spec == null ? null : await _previewKey(spec, name);
      if (!mounted || token != _previewToken) return;
      temporary = await Directory.systemTemp.createTemp('srb-optical-');
      final png = File('${temporary.path}${Platform.pathSeparator}preview.png');
      final result = await _run([
        'layout-preview',
        '--spec',
        _specPath,
        '--stage',
        name,
        '--png',
        png.path,
        '--template',
        widget.reportPath,
        '--svg-root',
        widget.svgRoot,
        '--xlsm',
        widget.xlsmPath,
      ]);
      if (!mounted || token != _previewToken) return;
      if (result.exitCode != 0) {
        throw OpticalLayoutException(
          result.stderr.trim().isEmpty
              ? l10n.layoutPreviewFailed
              : result.stderr.trim(),
        );
      }
      final preview = StagePreview.fromJson(
        decodeCommandJson(result.stdout),
        pngPath: png.path,
      );
      final image = await png.exists() ? await png.readAsBytes() : null;
      if (!mounted || token != _previewToken) return;
      _renderedPreviewKey = key;
      setState(() {
        _previewImage = image;
        _preview = preview;
        _previewing = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || token != _previewToken) return;
      setState(() {
        _previewing = false;
        _error = error is OpticalLayoutException
            ? error.message
            : error.toString();
      });
      if (propagateError) rethrow;
    } finally {
      if (temporary != null) await temporary.delete(recursive: true);
    }
  }

  Future<void> _selectStage(String name) async {
    if (_stageName == name || _writing || _invalidFields) return;
    _debounce?.cancel();
    _applyFields();
    final spec = _spec;
    if (spec != null) {
      await _persistSpec(spec);
    }
    if (!mounted) return;
    _resetPreviewZoom();
    setState(() {
      _stageName = name;
      _syncStageFields();
    });
    await _refreshPreview();
  }

  void _setPattern(String pattern) {
    final spec = _spec;
    final stage = _currentStage;
    if (spec == null ||
        stage == null ||
        stage.pattern == pattern ||
        _invalidFields)
      return;
    _applyFields();
    stage.pattern = pattern;
    stage.params = [];
    if (isTopPattern(pattern) && !stage.views.contains('top')) {
      stage.views = [...stage.views, 'top'];
    }
    _setField('spacing', '');
    final cameras = spec.camerasOf(stage.name);
    for (var index = 0; index < cameras.length; index++) {
      _setField('angle-$index', '');
    }
    setState(() {});
    _scheduleSave(immediate: true);
  }

  void _setView(String view, bool enabled) {
    final stage = _currentStage;
    if (stage == null) return;
    stage.setView(view, enabled);
    setState(() {});
    _scheduleSave(immediate: true);
  }

  void _setShowLwd(bool enabled) {
    final spec = _spec;
    if (spec == null || spec.showLwd == enabled) return;
    spec.showLwd = enabled;
    setState(() {});
    _scheduleSave(immediate: true);
  }

  void _setShowWd(bool enabled) {
    final spec = _spec;
    if (spec == null || spec.showWd == enabled) return;
    spec.showWd = enabled;
    setState(() {});
    _scheduleSave(immediate: true);
  }

  Future<void> _resetStage() async {
    final spec = _spec;
    final name = _stageName;
    if (spec == null || name == null) return;
    _debounce?.cancel();
    resetStageInputs(spec, name);
    _syncStageFields();
    setState(() => _filled = []);
    await _saveAndPreview();
  }

  Future<bool> _writeSlides() async {
    final l10n = AppLocalizations.of(context);
    if (_writing || _invalidFields) return false;
    _debounce?.cancel();
    setState(() {
      _writing = true;
      _error = null;
    });
    try {
      final spec = _spec;
      var reusePreview = false;
      if (spec != null && _renderedPreviewKey != null && _error == null) {
        _applyFields();
        _applyAppearance(spec);
        final key = await _previewKey(spec, _stageName);
        reusePreview = key == _renderedPreviewKey;
      }
      if (!mounted) return false;
      if (reusePreview && spec != null) {
        // 表示中のプレビューが最新なら、保存だけ行って書き込みへ進む。
        await _persistSpec(spec);
      } else {
        await _saveAndPreview(propagateError: true);
      }
      final specPath = await _ensureSpecPath();
      final result = await _run([
        'fill-layout',
        widget.reportPath,
        '--spec',
        specPath,
        '--svg-root',
        widget.svgRoot,
        '--xlsm',
        widget.xlsmPath,
      ]);
      if (result.exitCode != 0) {
        throw OpticalLayoutException(
          result.stderr.trim().isEmpty
              ? l10n.layoutWriteFailed
              : result.stderr.trim(),
        );
      }
      if (!mounted) return false;
      setState(() {
        _filled = decodeFilledSlides(result.stdout);
        _writing = false;
      });
      widget.onWritten?.call();
      return true;
    } catch (error) {
      if (!mounted) return false;
      setState(() {
        _writing = false;
        _error = error is OpticalLayoutException
            ? error.message
            : error.toString();
      });
      return false;
    }
  }

  OpticalStage? get _currentStage {
    final spec = _spec;
    final name = _stageName;
    if (spec == null || name == null) return null;
    return spec.stageNamed(name);
  }

  Widget? _cachedForm;
  Widget? _cachedStages;
  final Map<bool, Widget> _cachedPreviews = {};

  void _invalidateCameraContent() {
    _cachedForm = null;
    _cachedStages = null;
    _cachedPreviews.clear();
  }

  @override
  void setState(VoidCallback fn) {
    _invalidateCameraContent();
    super.setState(fn);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _invalidateCameraContent();
  }

  @override
  void didUpdateWidget(covariant CameraLayoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 遷移ボタンだけの変更では、入力欄とプレビューを再利用する。
    if (oldWidget.reportDirectory != widget.reportDirectory ||
        oldWidget.reportPath != widget.reportPath ||
        oldWidget.xlsmPath != widget.xlsmPath ||
        oldWidget.svgRoot != widget.svgRoot ||
        oldWidget.pythonExecutable != widget.pythonExecutable ||
        oldWidget.run != widget.run ||
        oldWidget.initialSpec != widget.initialSpec ||
        oldWidget.settings != widget.settings ||
        oldWidget.embedded != widget.embedded) {
      _invalidateCameraContent();
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _invalidateCameraContent();
  }

  Widget _cachedPreviewPane(AppLocalizations l10n, {bool notesBelow = false}) {
    return _cachedPreviews.putIfAbsent(
      notesBelow,
      () => _previewPane(l10n, notesBelow: notesBelow),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spec = _spec;
    final body = _loading
        ? Center(child: Text(l10n.layoutLoading))
        : spec == null || spec.stages.isEmpty
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NoticeBanner(
                    kind: _error != null ? NoticeKind.error : NoticeKind.info,
                    message: _error ?? l10n.layoutNoStages,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => unawaited(_load()),
                      child: Text(l10n.layoutReload),
                    ),
                  ],
                ],
              ),
            ),
          )
        : Column(
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: NoticeBanner(kind: NoticeKind.error, message: _error!),
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _cachedStages ??= _StageList(
                      stages: spec.stages,
                      selected: _stageName,
                      onSelect: (name) => unawaited(_selectStage(name)),
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: _editor(context, spec)),
                  ],
                ),
              ),
            ],
          );
    if (widget.embedded) return body;
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).layoutTitle)),
      body: body,
    );
  }

  Widget _editor(BuildContext context, OpticalSpec spec) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final stage = _currentStage;
    if (stage == null) return const SizedBox.shrink();
    final cameras = spec.camerasOf(stage.name);
    final lights = spec.lightsOf(stage.name);
    // プレビュー前の書き込みは、見た目を確認できないまま確定するため無効にする
    final canEdit = !_writing && !_loading;
    final canWrite =
        canEdit && !_invalidFields && !_previewing && _preview != null;
    final layoutWriteReason = () {
      if (_writing || _loading) return null;
      if (_previewing) return l10n.layoutWriteNeedsPreview;
      if (_invalidFields) return l10n.layoutWriteInvalid;
      if (_preview == null) return l10n.layoutWriteNoPreview;
      return null;
    }();
    final nextEnabled = canEdit && !widget.continuing && widget.canContinue;
    final layoutNextReason = () {
      if (_writing || _loading || widget.continuing) return null;
      if (!canEdit) return null;
      if (!widget.canContinue) return l10n.layoutNextNeedsWrite;
      return null;
    }();
    final form = _cachedForm ??= AbsorbPointer(
      absorbing: !canEdit,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionCard(child: _stageSettings(l10n, spec, stage, cameras)),
            const SizedBox(height: 12),
            _sectionCard(
              title: l10n.layoutCameras,
              child: _cameraTable(l10n, cameras),
            ),
            const SizedBox(height: 12),
            _sectionCard(
              title: l10n.layoutLights,
              child: _lightTable(l10n, spec, stage.name, lights),
            ),
          ],
        ),
      ),
    );
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide = constraints.maxWidth >= 1000;
              if (sideBySide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 11, child: form),
                    const VerticalDivider(width: 1),
                    Expanded(
                      flex: 9,
                      child: _cachedPreviewPane(l10n, notesBelow: true),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  Expanded(flex: 2, child: form),
                  const Divider(height: 1),
                  Expanded(flex: 3, child: _cachedPreviewPane(l10n)),
                ],
              );
            },
          ),
        ),
        Material(
          color: theme.colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                OutlinedButton(
                  key: const Key('layout-reset'),
                  onPressed: canEdit ? () => unawaited(_resetStage()) : null,
                  child: Text(l10n.layoutReset),
                ),
                IconButton(
                  tooltip: l10n.layoutReload,
                  icon: const Icon(Icons.refresh),
                  onPressed: canEdit && !_invalidFields
                      ? _reloadEquipment
                      : null,
                ),
                const Spacer(),
                if (_previewing || _writing || widget.continuing)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                withDisabledReason(
                  enabled: canWrite,
                  reason: layoutWriteReason,
                  child: FilledButton(
                    key: const Key('layout-write'),
                    onPressed: canWrite
                        ? () => unawaited(_writeSlides())
                        : null,
                    child: Text(
                      _writing ? l10n.layoutWriting : l10n.layoutWrite,
                    ),
                  ),
                ),
                if (widget.onContinue != null) ...[
                  const SizedBox(width: 8),
                  withDisabledReason(
                    enabled: canWrite,
                    reason: layoutWriteReason,
                    child: OutlinedButton(
                      key: const Key('layout-write-next'),
                      onPressed: canWrite
                          ? () async {
                              final ok = await _writeSlides();
                              if (ok && mounted) {
                                await widget.onContinue!();
                              }
                            }
                          : null,
                      child: Text(l10n.layoutWriteAndNext),
                    ),
                  ),
                  const SizedBox(width: 8),
                  withDisabledReason(
                    enabled: nextEnabled,
                    reason: layoutNextReason,
                    child: FilledButton.icon(
                      key: const Key('layout-next'),
                      onPressed: nextEnabled
                          ? () => unawaited(widget.onContinue!())
                          : null,
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: Text(
                        widget.continuing
                            ? l10n.openingResultEditor
                            : l10n.stepNext,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionCard({String? title, required Widget child}) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(title, style: theme.textTheme.titleSmall),
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }

  Widget _stageSettings(
    AppLocalizations l10n,
    OpticalSpec spec,
    OpticalStage stage,
    List<OpticalCamera> cameras,
  ) {
    final theme = Theme.of(context);
    final angles = defaultAngles(stage.pattern, cameras.length);
    final choices = patternsForCameraCount(cameras.length);
    final patternValue = choices.contains(stage.pattern)
        ? stage.pattern
        : choices.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(stage.name, style: theme.textTheme.titleMedium),
        const SizedBox(height: 14),
        _groupLabel(theme, l10n.layoutSectionPlacement),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            SizedBox(
              key: ValueKey('layout-pattern-host-${stage.name}-$patternValue'),
              width: 196,
              child: DropdownButtonFormField<String>(
                key: const Key('layout-pattern'),
                initialValue: patternValue,
                isExpanded: true,
                decoration: InputDecoration(labelText: l10n.layoutPattern),
                items: [
                  for (final pattern in choices)
                    DropdownMenuItem(value: pattern, child: Text(pattern)),
                ],
                onChanged: (value) {
                  if (value != null) _setPattern(value);
                },
              ),
            ),
            if (stage.pattern == '並列')
              _NumberField(
                label: l10n.layoutSpacing,
                controller: _field(
                  'spacing',
                  stage.params.isEmpty
                      ? ''
                      : formatOptionalNumber(stage.params.first),
                ),
                hint: l10n.layoutSpacingHint,
                onChanged: (_) => _scheduleSave(),
              )
            else
              for (var index = 0; index < cameras.length; index++)
                _NumberField(
                  label: '${cameras[index].id} ${l10n.layoutTilt}',
                  controller: _field(
                    'angle-$index',
                    formatOptionalNumber(
                      index < stage.params.length ? stage.params[index] : null,
                    ),
                  ),
                  hint: index < angles.length
                      ? formatOptionalNumber(angles[index])
                      : l10n.layoutAutoHint,
                  onChanged: (_) => _scheduleSave(),
                ),
            _NumberField(
              label: l10n.layoutWorkWidth,
              controller: _field(
                'work',
                formatOptionalNumber(stage.workWidthMm),
              ),
              hint: formatOptionalNumber(spec.workWidthMm),
              onChanged: (_) => _scheduleSave(),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _groupLabel(theme, l10n.layoutSectionLightPlace),
        const SizedBox(height: 10),
        SizedBox(
          width: 240,
          child: DropdownButtonFormField<String>(
            key: const Key('layout-light-xy-origin'),
            initialValue: normalizeLightXyOrigin(stage.lightXyOrigin),
            isExpanded: true,
            decoration: InputDecoration(labelText: l10n.layoutLightXyOrigin),
            items: [
              DropdownMenuItem(
                value: opticalLightXyWork,
                child: Text(l10n.layoutLightXyWork),
              ),
              DropdownMenuItem(
                value: opticalLightXyCamera,
                child: Text(l10n.layoutLightXyCamera),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              final previous = normalizeLightXyOrigin(stage.lightXyOrigin);
              final next = normalizeLightXyOrigin(value);
              if (previous == next) return;
              _applyFields();
              for (final light in spec.lightsOf(stage.name)) {
                final camera = _preview?.cameras[light.base];
                rebaseLightXy(
                  light: light,
                  fromOrigin: previous,
                  toOrigin: next,
                  focusX: camera?.focusXMm ?? camera?.offsetXMm ?? 0,
                  focusY: camera?.focusYMm ?? 0,
                );
              }
              stage.lightXyOrigin = next;
              _syncStageFields();
              setState(() {});
              _scheduleSave(immediate: true);
            },
          ),
        ),
        const SizedBox(height: 16),
        _groupLabel(theme, l10n.layoutSectionDisplay),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilterChip(
              label: Text(l10n.layoutViewFront),
              selected: stage.showsFront,
              onSelected: (value) => _setView('front', value),
            ),
            FilterChip(
              key: const Key('layout-view-top'),
              label: Text(l10n.layoutViewTop),
              selected: stage.showsTop,
              onSelected: (value) => _setView('top', value),
            ),
            FilterChip(
              key: const Key('layout-view-rear'),
              label: Text(l10n.layoutViewRear),
              selected: stage.showsRear,
              onSelected: (value) => _setView('rear', value),
            ),
            FilterChip(
              key: const Key('layout-show-lwd'),
              label: Text(l10n.layoutShowLwd),
              selected: spec.showLwd,
              onSelected: _setShowLwd,
            ),
            FilterChip(
              key: const Key('layout-show-wd'),
              label: Text(l10n.layoutShowWd),
              selected: spec.showWd,
              onSelected: _setShowWd,
            ),
          ],
        ),
      ],
    );
  }

  Widget _cameraTable(AppLocalizations l10n, List<OpticalCamera> cameras) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < cameras.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          _itemCard(
            theme,
            title: cameras[index].id,
            details: [
              '${l10n.layoutCameraModel}  ${cameras[index].cameraModel}',
              '${l10n.layoutLensModel}  ${cameras[index].lensModel}',
            ],
            flags: cameras[index].flags,
            children: [
              _groupLabel(
                theme,
                '${l10n.layoutGroupPosition}・${l10n.layoutOrientation}',
              ),
              const SizedBox(height: 8),
              _FieldRow(
                children: [
                  _NumberField(
                    label: l10n.layoutTilt,
                    controller: _field(
                      'tilt-${cameras[index].id}',
                      formatOptionalNumber(cameras[index].tiltDeg),
                    ),
                    hint: _hint(_preview?.cameras[cameras[index].id]?.tiltDeg),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  _NumberField(
                    label: l10n.layoutWd,
                    controller: _field(
                      'wd-${cameras[index].id}',
                      formatOptionalNumber(cameras[index].wdMm),
                    ),
                    hint: _hint(_preview?.cameras[cameras[index].id]?.wdMm),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  _NumberField(
                    label: l10n.layoutOffsetX,
                    controller: _field(
                      'x-${cameras[index].id}',
                      formatOptionalNumber(cameras[index].offsetXMm),
                    ),
                    hint: _hint(
                      _preview?.cameras[cameras[index].id]?.offsetXMm,
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  if (isTopPattern(_currentStage?.pattern ?? ''))
                    _NumberField(
                      label: '方位°',
                      controller: _field(
                        'az-${cameras[index].id}',
                        formatOptionalNumber(cameras[index].azimuthDeg),
                      ),
                      hint: formatOptionalNumber(
                        defaultAngles(_currentStage?.pattern ?? '', cameras.length)[index],
                      ),
                      onChanged: (_) => _scheduleSave(),
                    ),
                  if (isTopPattern(_currentStage?.pattern ?? ''))
                    _NumberField(
                      label: '位置Y mm',
                      controller: _field(
                        'y-${cameras[index].id}',
                        formatOptionalNumber(cameras[index].offsetYMm),
                      ),
                      hint: '0',
                      onChanged: (_) => _scheduleSave(),
                    ),
                  _DropdownBox(
                    key: ValueKey(
                      'layout-orientation-host-${cameras[index].id}:${cameras[index].orientation}',
                    ),
                    width: 156,
                    child: DropdownButtonFormField<int>(
                      key: Key('layout-orientation-${cameras[index].id}'),
                      isExpanded: true,
                      initialValue: normalizeCameraOrientation(
                        cameras[index].orientation,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: l10n.layoutOrientation,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 0,
                          child: Text(l10n.layoutOrientationNormal),
                        ),
                        DropdownMenuItem(
                          value: 90,
                          child: Text(l10n.layoutOrientationRot90),
                        ),
                        DropdownMenuItem(
                          value: 180,
                          child: Text(l10n.layoutOrientationRot180),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null ||
                            value == cameras[index].orientation) {
                          return;
                        }
                        cameras[index].orientation = value;
                        setState(() {});
                        _scheduleSave(immediate: true);
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _lightTable(
    AppLocalizations l10n,
    OpticalSpec spec,
    String stageName,
    List<OpticalLight> lights,
  ) {
    final bases = <String>{
      opticalBaseWork,
      for (final camera in spec.camerasOf(stageName)) camera.id,
      for (final light in lights) light.base,
    };
    String baseValue(OpticalLight light) =>
        bases.contains(light.base) ? light.base : opticalBaseWork;
    String kindValue(OpticalLight light) =>
        light.kind == 'backlight' ? 'backlight' : 'front';
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < lights.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          _itemCard(
            theme,
            title: lights[index].id,
            details: ['${l10n.layoutLightModel}  ${lights[index].model}'],
            flags: lights[index].flags,
            children: [
              _groupLabel(
                theme,
                '${l10n.layoutGroupMount}・${l10n.layoutGroupSide}',
              ),
              const SizedBox(height: 8),
              _FieldRow(
                children: [
                  _DropdownBox(
                    width: 156,
                    child: DropdownButtonFormField<String>(
                      key: Key(
                        'layout-base-${lights[index].id}:${baseValue(lights[index])}',
                      ),
                      isExpanded: true,
                      initialValue: baseValue(lights[index]),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: l10n.layoutBase,
                      ),
                      items: [
                        for (final base in bases)
                          DropdownMenuItem(value: base, child: Text(base)),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        lights[index].base = value;
                        setState(() {});
                        _scheduleSave(immediate: true);
                      },
                    ),
                  ),
                  _DropdownBox(
                    width: 156,
                    child: DropdownButtonFormField<String>(
                      key: Key(
                        'layout-kind-${lights[index].id}:${kindValue(lights[index])}',
                      ),
                      isExpanded: true,
                      initialValue: kindValue(lights[index]),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: l10n.layoutKind,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'front',
                          child: Text(l10n.layoutKindFront),
                        ),
                        DropdownMenuItem(
                          value: 'backlight',
                          child: Text(l10n.layoutKindBacklight),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == null) return;
                        lights[index].kind = value;
                        setState(() {});
                        _scheduleSave(immediate: true);
                      },
                    ),
                  ),
                  _NumberField(
                    label: l10n.layoutLwd,
                    controller: _field(
                      'dist-${lights[index].id}',
                      formatOptionalNumber(lights[index].distanceMm),
                    ),
                    hint: _hint(
                      _preview?.lights[lights[index].id]?.resolvedLwdMm,
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  _NumberField(
                    label: l10n.layoutLightSideAngle,
                    controller: _field(
                      'lang-${lights[index].id}',
                      formatOptionalNumber(lights[index].angleDeg),
                    ),
                    hint: _hint(_preview?.lights[lights[index].id]?.angleDeg),
                    onChanged: (_) => _scheduleSave(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _groupLabel(theme, l10n.layoutGroupTop),
              const SizedBox(height: 8),
              _FieldRow(
                children: [
                  _NumberField(
                    label: l10n.layoutLightX,
                    controller: _field(
                      'lx-${lights[index].id}',
                      formatOptionalNumber(lights[index].xMm),
                    ),
                    hint: _hint(_preview?.lights[lights[index].id]?.topXMm),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  _NumberField(
                    label: l10n.layoutLightY,
                    controller: _field(
                      'ly-${lights[index].id}',
                      formatOptionalNumber(lights[index].yMm),
                    ),
                    hint: _hint(_preview?.lights[lights[index].id]?.topYMm),
                    onChanged: (_) => _scheduleSave(),
                  ),
                  _NumberField(
                    label: l10n.layoutLightTopAngle,
                    controller: _field(
                      'ltop-${lights[index].id}',
                      formatOptionalNumber(lights[index].topAngleDeg),
                    ),
                    hint: _hint(
                      _preview?.lights[lights[index].id]?.topAngleDeg,
                    ),
                    onChanged: (_) => _scheduleSave(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _groupLabel(ThemeData theme, String text) {
    return Text(text, style: theme.textTheme.labelLarge);
  }

  Widget _itemCard(
    ThemeData theme, {
    required String title,
    required List<String> details,
    required List<String> flags,
    required List<Widget> children,
  }) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            for (final line in details)
              Text(line, style: theme.textTheme.bodySmall),
            const SizedBox(height: 10),
            ...children,
            if (flags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                flags.join('\n'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _previewPane(AppLocalizations l10n, {bool notesBelow = false}) {
    final theme = Theme.of(context);
    final notes = <String>[
      ...?_preview?.notes,
      for (final note in _readerNotes)
        if (_preview?.notes.contains(note) != true) note,
    ];
    final interference = notes.where(isInterferenceNote).toList();
    final rest = notes.where((note) => !isInterferenceNote(note)).toList();
    final png = _preview?.pngPath;
    final image = _previewImage;
    final notesPanel = _layoutNotesPanel(
      l10n,
      theme,
      interference,
      rest,
      compact: notesBelow,
    );
    final previewCard = Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Text(l10n.layoutPreview, style: theme.textTheme.titleSmall),
                const Spacer(),
                IconButton(
                  key: const Key('layout-zoom-out'),
                  tooltip: l10n.layoutZoomOut,
                  onPressed: image == null
                      ? null
                      : () => _zoomPreview(1 / _previewZoomStep),
                  icon: const Icon(Icons.remove),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  key: const Key('layout-zoom-fit'),
                  tooltip: l10n.layoutZoomFit,
                  onPressed: image == null ? null : _resetPreviewZoom,
                  icon: const Icon(Icons.fit_screen),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  key: const Key('layout-zoom-in'),
                  tooltip: l10n.layoutZoomIn,
                  onPressed: image == null
                      ? null
                      : () => _zoomPreview(_previewZoomStep),
                  icon: const Icon(Icons.add),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (image != null)
                  LayoutBuilder(
                    builder: (context, constraints) {
                      return InteractiveViewer(
                        key: ValueKey('layout-preview-viewer-$_stageName'),
                        transformationController: _previewTransform,
                        minScale: _previewMinScale,
                        maxScale: _previewMaxScale,
                        boundaryMargin: const EdgeInsets.all(48),
                        child: SizedBox(
                          width: constraints.maxWidth,
                          height: constraints.maxHeight,
                          child: Image.memory(
                            image,
                            key: ValueKey(png),
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                Center(child: Text(l10n.layoutNoPreview)),
                          ),
                        ),
                      );
                    },
                  )
                else
                  Center(child: Text(l10n.layoutNoPreview)),
                if (_previewing)
                  ColoredBox(
                    color: theme.colorScheme.surface.withValues(alpha: 0.55),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 28,
                            height: 28,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            l10n.layoutPreviewing,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (notesBelow) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: previewCard),
            const SizedBox(height: 8),
            notesPanel,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          Expanded(child: previewCard),
          const SizedBox(width: 12),
          SizedBox(width: 280, child: notesPanel),
        ],
      ),
    );
  }

  Widget _layoutNotesPanel(
    AppLocalizations l10n,
    ThemeData theme,
    List<String> interference,
    List<String> rest, {
    required bool compact,
  }) {
    final title = interference.isEmpty
        ? l10n.layoutNotes
        : '${l10n.layoutNotes} (${interference.length})';
    final body = <Widget>[
      for (final note in interference)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: NoticeBanner(
            kind: NoticeKind.warning,
            message: note,
            dense: true,
          ),
        ),
      for (final note in rest)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(note, style: theme.textTheme.bodySmall),
        ),
      for (final slide in _filled)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(_filledLine(slide), style: theme.textTheme.bodySmall),
        ),
    ];
    if (compact) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: const Key('layout-notes'),
          initiallyExpanded: interference.isNotEmpty,
          title: Text(title, style: theme.textTheme.titleSmall),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: body,
              ),
            ),
          ],
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListView(
        key: const Key('layout-notes'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          ...body,
        ],
      ),
    );
  }

  String _filledLine(FilledLayoutSlide slide) {
    final scale = slide.scale == null
        ? ''
        : '  ${formatOptionalNumber(slide.scale)}';
    final created = slide.created ? ' +' : '';
    return '${slide.stage}: ${slide.slide} #${slide.index}$scale$created';
  }

  String _hint(double? value) {
    final text = formatOptionalNumber(value);
    return text.isEmpty ? AppLocalizations.of(context).layoutAutoHint : text;
  }
}

class _StageList extends StatelessWidget {
  const _StageList({
    required this.stages,
    required this.selected,
    required this.onSelect,
  });

  final List<OpticalStage> stages;
  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      child: SizedBox(
        width: 160,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(l10n.layoutStages, style: theme.textTheme.titleSmall),
            ),
            for (final stage in stages)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: ListTile(
                  key: Key('layout-stage-${stage.name}'),
                  selected: stage.name == selected,
                  selectedTileColor: scheme.primaryContainer,
                  selectedColor: scheme.onPrimaryContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  dense: true,
                  title: Text(stage.name),
                  onTap: () => onSelect(stage.name),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// カメラと照明の入力欄を、共通の4列に揃えて並べる。
/// 幅が足りないときは読める幅まで縮め、それでも入らないときだけ折り返す。
class _FieldRow extends StatelessWidget {
  const _FieldRow({required this.children});

  final List<Widget> children;

  static const double _spacing = 12;
  static const int _columns = 4;
  static const double _preferredWidth = 156;

  double _labelMinimum(BuildContext context, String label) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final painter = TextPainter(
      text: TextSpan(text: label, style: Theme.of(context).textTheme.bodyLarge),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final needed = painter.width + 32;
    painter.dispose();
    final base = 88 * (scale > 1 ? scale : 1.0);
    return needed > base ? needed : base;
  }

  /// 各列に入るカメラと照明の項目のうち、最も広いものが読める幅。
  List<double> _minimums(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final factor = scale > 1 ? scale : 1.0;
    final labels = [
      [l10n.layoutTilt, l10n.layoutLightX],
      [l10n.layoutWd, l10n.layoutLightY],
      [l10n.layoutOffsetX, l10n.layoutLwd, l10n.layoutLightTopAngle],
      [l10n.layoutLightSideAngle],
    ];
    // 基準、種類、向きの選択欄
    final dropdowns = [120.0, 148.0, 0.0, 112.0];
    return [
      for (var i = 0; i < _columns; i++)
        [
          dropdowns[i] * factor,
          for (final label in labels[i]) _labelMinimum(context, label),
        ].reduce(math.max),
    ];
  }

  Widget _sized(Widget child, double width) {
    if (child is _NumberField) {
      return _NumberField(
        label: child.label,
        controller: child.controller,
        hint: child.hint,
        onChanged: child.onChanged,
        width: width,
      );
    }
    if (child is _DropdownBox) {
      return _DropdownBox(key: child.key, width: width, child: child.child);
    }
    return child;
  }

  /// 各列の最小幅を守りながら、できるだけ同じ幅にする。
  List<double> _distribute(List<double> mins, double total) {
    var lo = 0.0;
    var hi = total;
    for (var n = 0; n < 40; n++) {
      final mid = (lo + hi) / 2;
      final sum = mins.fold<double>(0, (a, m) => a + math.max(m, mid));
      if (sum > total) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return [for (final m in mins) math.max(m, lo)];
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth;
        const gaps = _spacing * (_columns - 1);
        List<double> widths = List<double>.filled(_columns, _preferredWidth);
        if (available.isFinite &&
            _preferredWidth * _columns + gaps > available) {
          final mins = _minimums(context);
          final minimum = mins.fold<double>(0, (a, m) => a + m);
          if (available - gaps >= minimum) {
            widths = _distribute(mins, available - gaps);
          } else if (available < _preferredWidth) {
            widths = List<double>.filled(_columns, available);
          }
        }
        return Wrap(
          spacing: _spacing,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            for (var i = 0; i < children.length; i++)
              _sized(children[i], widths[i]),
          ],
        );
      },
    );
  }
}

class _DropdownBox extends StatelessWidget {
  const _DropdownBox({super.key, required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(width: width, child: child);
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.label,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.width = 156,
  });

  final double width;
  final String label;
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          controller: controller,
          onChanged: onChanged,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            errorText: invalidOpticalNumber(value.text)
                ? _numberError(context)
                : null,
          ),
        ),
      ),
    );
  }
}

String _numberError(BuildContext context) =>
    AppLocalizations.of(context).numberRequired;
