import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/library_storage.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/roi_persist.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

AppLocalizations get _l => AppLocale.current;

/// Python IPC 層の薄いラッパ。すべての操作は AppState を更新する。
///
/// 1 つの ReportSession を使い、各コマンドの実行後に layout / project JSON を反映する。
class ReportService {
  ReportService(this._state) {
    reportLayoutReady = (_) {};
    _state.onLibraryChanged = _onLibraryChanged;
  }

  String? _libraryProject;
  Future<void> _librarySync = Future<void>.value();
  int _libraryPending = 0;
  Object? _librarySyncError;
  Map<String, Object?>? _failedLibraryBefore;

  Map<String, Object?> _encodeCurrentLibrary([List<LibrarySource>? sources]) {
    final project = _state.projectPath ?? '';
    return encodeLibrary(
      sources ?? _state.librarySources,
      importedPath: (image) => _importedPaths[(project, image.id)],
    );
  }

  void _onLibraryChanged(List<LibrarySource> previous) {
    final project = _libraryProject;
    if (project == null || project != _state.projectPath) return;
    final library = _encodeCurrentLibrary();
    final before = _failedLibraryBefore ?? _encodeCurrentLibrary(previous);
    _queueLibrarySync(project, library, before);
  }

  void _queueLibrarySync(
    String project,
    Map<String, Object?> library,
    Map<String, Object?> before,
  ) {
    _libraryPending++;
    // 送信前から未保存として扱い、閉じるときの確認を省かない。
    reportSession.dirty = true;
    final operation = reportSession.updateLibrary(
      projectPath: project,
      library: library,
      before: before,
    );
    _librarySync = _librarySync.then((_) async {
      try {
        await operation;
        _librarySyncError = null;
        _failedLibraryBefore = null;
        if (_state.projectPath == project) {
          _state.setHistory(
            canUndo: reportSession.canUndo,
            canRedo: reportSession.canRedo,
          );
          _state.updateStoredLibraryDocument(reportSession.projectJson);
        }
      } catch (exc) {
        _librarySyncError = exc;
        _failedLibraryBefore ??= before;
        if (_state.projectPath == project) {
          reportSession.dirty = true;
          _state.setError('画像ソースの変更を記録できませんでした。保存をやり直してください。\n$exc');
        }
      } finally {
        _libraryPending--;
      }
    });
  }

  bool _importedLibraryChanged = false;

  Future<void> _syncImportedLibraryPaths() async {
    await _flushLibrary();
    if (!_importedLibraryChanged) return;
    final project = _libraryProject;
    if (project == null ||
        project != _state.projectPath ||
        reportSession.projectDocument?['imageLibrary'] == null) {
      return;
    }
    await reportSession.updateLibrary(
      projectPath: project,
      library: _encodeCurrentLibrary(),
      metadataOnly: true,
    );
    _importedLibraryChanged = false;
  }

  Future<void> _flushLibrary() async {
    while (_libraryPending > 0) {
      await _librarySync;
    }
    if (_librarySyncError != null) {
      final project = _libraryProject;
      if (project == null || project != _state.projectPath) {
        throw FormatException(_librarySyncError.toString());
      }
      final library = _encodeCurrentLibrary();
      final before = _failedLibraryBefore ?? library;
      _queueLibrarySync(project, library, before);
      await _librarySync;
      if (_librarySyncError != null) {
        throw FormatException(_librarySyncError.toString());
      }
    }
  }

  void _enableLibraryTracking() {
    _libraryProject = _state.projectPath;
    _librarySyncError = null;
    _failedLibraryBefore = null;
  }

  final AppState _state;
  Directory? _tempDirectory;
  final Map<(String, String), String> _registeredIds = {};
  final Map<(String, String), String> _importedPaths = {};
  Timer? _geometryDebounce;
  _PendingGeometry? _pendingGeometry;
  Timer? _issueSummaryDebounce;

  /// 評価フォルダの撮像編集用ワークスペースを開く。無ければ作る。
  Future<void> openEvaluationEditor() async {
    final evaluation = _state.evaluationCase;
    if (evaluation == null) return;
    _state.setBusy(true, status: _l.openingResultEditor);
    try {
      final reportName =
          evaluation.reportName ??
          evaluation.request.reportNameFor(DateTime.now());
      final reportDirectory = evaluation.reportDirectory;
      final reportPath = _joinPath(reportDirectory, '$reportName.pptx');
      final workspace = await resolveCaseWorkspace(reportDirectory);
      await rememberEvaluationDirectory(
        workspace: workspace,
        evaluationDirectory: reportDirectory,
      );
      await rememberEvaluationReport(
        workspace: workspace,
        reportPath: reportPath,
      );
      final projectFile = File(_joinPath(workspace, 'project.json'));
      if (await projectFile.exists()) {
        Object? existing;
        try {
          existing = jsonDecode(await projectFile.readAsString());
        } on FormatException {
          existing = null;
        } on IOException {
          existing = null;
        }
        if (existing is! Map) {
          throw FormatException('project.json を読めません。ワークスペースを自動置換しません。');
        }
        final design = existing['designMaster'];
        final orientation = design is Map ? design['orientation'] : null;
        final trimmed = orientation is String ? orientation.trim() : '';
        final String? existingPaper = trimmed.isEmpty ? null : trimmed;
        if (existingPaper != null && existingPaper != _state.paper) {
          _state.setPaper(existingPaper);
        }
        await openProject(projectFile.path);
        return;
      }
      await createProject(
        directory: workspace,
        paper: _state.paper,
        preset: _state.reportPreset,
        replace: false,
      );
    } catch (exc) {
      _state.setError(exc.toString());
      rethrow;
    } finally {
      if (_state.busy) {
        _state.setBusy(false);
      }
    }
  }

  /// 新規プロジェクトを作って開く。
  ///
  /// [paper] は '16x9' / 'portrait' / 'landscape'。
  Future<void> createProject({
    required String directory,
    required String paper,
    String preset = 'horizontal-2',
    bool replace = false,
  }) async {
    final python = _requirePython(directory);
    final projectPath = _joinPath(directory, 'project.json');
    final layoutPath = _joinPath(directory, 'layout.json');
    final pptxPath = _joinPath(directory, 'report.pptx');
    final templatePptx = AppSettings.instance.defaults.templateFor(paper);
    _state.setBusy(true, status: _l.creatingProject);
    try {
      // 既存の new-project コマンド。horizontal 2 枚 + 説明文で始める。
      final res = await reportSession.run(python, [
        'new-project',
        directory,
        '--paper',
        paper,
        if (templatePptx != null) ...['--template-pptx', templatePptx],
        if (replace) '--replace',
      ]);
      _throwOnError(res, _l.cannotCreateProject);
      await reportSession.open(
        pythonExecutable: python,
        projectPath: projectPath,
        layoutPath: layoutPath,
        pptxPath: pptxPath,
      );
      _state.setProject(
        directory: directory,
        projectPath: projectPath,
        layoutPath: layoutPath,
        pptxPath: pptxPath,
      );
      _state.setEvaluationDirectory(await readEvaluationDirectory(directory));
      _state.setEvaluationReportPath(await readEvaluationReport(directory));
      await _refresh();
      if (_libraryProject != null && _libraryProject != projectPath) {
        _libraryProject = null;
        _state.restoreLibrarySources([]);
      }
      _enableLibraryTracking();
      _state.setPreset(preset);
      if (preset != 'horizontal-2') {
        await pickLayout(preset: preset);
      }
      _state.reach(WorkflowStep.master);
      _state.setStep(WorkflowStep.master);
      _state.setStatus(_l.projectCreated);
    } catch (exc) {
      _state.setError(exc.toString());
      rethrow;
    } finally {
      _state.setBusy(false);
    }
  }

  /// 既存プロジェクトを開く。
  Future<void> openProject(String projectPath) async {
    final directory = File(projectPath).parent.path;
    final layoutPath = _joinPath(directory, 'layout.json');
    final pptxPath = _joinPath(directory, 'report.pptx');
    final python = _requirePython(directory);
    _state.setBusy(true, status: _l.openingProject);
    var batching = false;
    try {
      await reportSession.open(
        pythonExecutable: python,
        projectPath: projectPath,
        layoutPath: layoutPath,
        pptxPath: pptxPath,
      );
      _state.beginNotificationBatch();
      batching = true;
      _state.setProject(
        directory: directory,
        projectPath: projectPath,
        layoutPath: layoutPath,
        pptxPath: pptxPath,
      );
      _state.setEvaluationDirectory(await readEvaluationDirectory(directory));
      _state.setEvaluationReportPath(await readEvaluationReport(directory));
      await _refresh();
      if (_libraryProject != null && _libraryProject != projectPath) {
        _libraryProject = null;
        _state.restoreLibrarySources([]);
      }
      _libraryProject = null;
      restoreLibraryFromProject();
      _enableLibraryTracking();
      final opened = (_state.slideCount > 1)
          ? WorkflowStep.expand
          : WorkflowStep.master;
      _state.reach(opened);
      _state.setStep(opened);
      _state.setStatus(_l.projectOpened);
    } catch (exc) {
      _state.setError(exc.toString());
      rethrow;
    } finally {
      try {
        _state.setBusy(false);
      } finally {
        if (batching) _state.endNotificationBatch();
      }
    }
  }

  Future<void> undo() async {
    if (!_state.hasOpenProject ||
        _state.busy ||
        (!_state.canUndo &&
            !_state.hasPendingSlideEdit &&
            _libraryPending == 0 &&
            _librarySyncError == null))
      return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.undoing);
    try {
      await _flushLibrary();
      await _state.flushSlideEdit();
      final res = await reportSession.run(python, [
        'undo',
        projectPath,
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotUndo);
      await _refresh();
      _restoreLibraryAfterHistory();
      final active = _activeSlideId();
      if (active != null) _state.selectSlide(active);
      _state.setStatus(_l.undone);
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  Future<void> redo() async {
    if (!_state.hasOpenProject || _state.busy || !_state.canRedo) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.redoing);
    try {
      await _flushLibrary();
      await _state.flushSlideEdit();
      if (!_state.canRedo) return;
      final res = await reportSession.run(python, [
        'redo',
        projectPath,
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotRedo);
      await _refresh();
      _restoreLibraryAfterHistory();
      final active = _activeSlideId();
      if (active != null) _state.selectSlide(active);
      _state.setStatus(_l.redone);
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  Future<void> save() async {
    if (!_state.hasOpenProject) return;
    _state.setBusy(true, status: _l.saving);
    try {
      await _flushPendingGeometryNow();
      await _state.flushSlideEdit();
      await _syncImportedLibraryPaths();
      await reportSession.save();
      await _refresh();
      _state.setStatus(_l.saved);
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// レイアウトプリセットを変える。
  ///
  /// [perSlide] のときは表示中のスライドだけ。無いときは 1 枚目の型と、それを共有しているスライド。
  Future<void> pickLayout({
    required String preset,
    String? caption,
    String? slideId,
    bool perSlide = false,
  }) async {
    final target = perSlide ? (slideId ?? _firstSlideId()) : null;
    if (perSlide && (target == null || target.isEmpty)) {
      _state.setError(_l.noSlideSelected);
      return;
    }
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.updatingTemplate);
    try {
      await _state.flushSlideEdit();
      final res = await reportSession.run(python, [
        'pick-layout',
        projectPath,
        '--preset',
        preset,
        if (target != null) ...['--slide', target],
        if (caption != null) ...['--caption', caption],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotChangeTemplate);
      if (target != null) {
        _state.setSlidePreset(target, preset);
        _state.selectSlide(target);
      } else {
        _state.setPreset(preset);
      }
      await _refresh();
      _state.setStatus(_l.templateUpdated);
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// 画像枠の役割を変える。
  Future<void> pickRole({required String frameId, required String role}) async {
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.updatingRoles);
    try {
      final res = await reportSession.run(python, [
        'pick-roles',
        projectPath,
        '--frame',
        frameId,
        '--role',
        role,
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotChangeRoles);
      await _refresh();
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// 選択した画像枠を 1+2 の入れ子に分割する。
  Future<void> splitFrame({
    required String frameId,
    String arrangement = 'left-right',
    String? slideId,
  }) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    final allSlides =
        _state.editAllSlides &&
        _state.step == WorkflowStep.expand &&
        _state.slideCount > 1;
    final targetSlide =
        slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1';
    _state.setBusy(true, status: _l.splittingFrame);
    try {
      final res = await reportSession.run(python, [
        'split-frame',
        projectPath,
        frameId,
        '--arrangement',
        arrangement,
        if (!allSlides && targetSlide.isNotEmpty) ...['--slide', targetSlide],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotSplitFrame);
      await _refresh();
      _state.selectFrame(frameId);
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// 選んだ隣接する画像枠を 1 枚の空枠に結合する。
  Future<void> mergeFrames({
    required List<String> frameIds,
    String? slideId,
  }) async {
    if (!_state.hasOpenProject) return;
    final ids = [
      for (final id in frameIds)
        if (id.trim().isNotEmpty) id.trim(),
    ];
    if (ids.length < 2) {
      _state.setError(_l.cannotMergeFrames);
      return;
    }
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    final allSlides =
        _state.editAllSlides &&
        _state.step == WorkflowStep.expand &&
        _state.slideCount > 1;
    final targetSlide =
        slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1';
    _state.setBusy(true, status: _l.mergingFrames);
    try {
      final res = await reportSession.run(python, [
        'merge-frames',
        projectPath,
        ...ids,
        if (!allSlides && targetSlide.isNotEmpty) ...['--slide', targetSlide],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotMergeFrames);
      final stdout = '${res.stdout}'.trim();
      final match = RegExp(r'^merged\s+(\S+)$').firstMatch(stdout);
      final mergedId = match?.group(1) ?? ids.first;
      await _refresh();
      _state.selectFrame(mergedId);
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// タイトル・見解のテンプレートを保存する。
  Future<void> setTemplates({
    String? title,
    String? caption,
    bool propagateError = false,
  }) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    try {
      final res = await reportSession.run(python, [
        'set-templates',
        projectPath,
        if (title != null) ...['--title', title],
        if (caption != null) ...['--caption', caption],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotSaveTemplates);
      _state.setTemplates(title: title, caption: caption);
      await _refresh();
    } catch (exc) {
      _state.setError(exc.toString());
      if (propagateError) rethrow;
    }
  }

  /// ライブラリの画像をプロジェクト素材として登録する。
  ///
  /// `records` は各画像の `path`, `group`, `task`, `listName`, `listComment`,
  /// `listIndex`, `fileName`, `note` を含む。
  Future<bool> registerLibrary({
    required List<LibraryImage> images,
    bool replace = true,
    bool keepBindings = false,
  }) async {
    if (images.isEmpty) return true;
    if (!_state.hasOpenProject) return false;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.registeringImages);
    File? recordsFile;
    try {
      final startIndex = replace ? 1 : (_maxListIndex() + 1);
      recordsFile = await _libraryRecords(images, startIndex);
      final res = await reportSession.run(python, [
        'register-source',
        projectPath,
        '--records',
        recordsFile.path,
        if (replace) '--replace',
        if (keepBindings) '--keep-bindings',
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotRegisterImages);
      final assetIds = const LineSplitter()
          .convert(res.stdout.toString())
          .where((line) => line.startsWith('asset '))
          .map((line) => line.substring(6))
          .toList();
      if (assetIds.length == images.length) {
        for (var i = 0; i < images.length; i++) {
          _registeredIds[(projectPath, images[i].id)] = assetIds[i];
        }
      }
      await _refresh();
      _state.setStatus(_l.registeredCount(images.length));
      return true;
    } catch (exc) {
      _state.setError(exc.toString());
      return false;
    } finally {
      if (recordsFile != null && await recordsFile.exists())
        await recordsFile.delete();
      _state.setBusy(false);
    }
  }

  Future<File> _libraryRecords(
    List<LibraryImage> images,
    int startIndex,
  ) async {
    final materialized = <Map<String, Object?>>[];
    for (var index = 0; index < images.length; index++) {
      final image = images[index];
      final path = await _materialize(image);
      materialized.add({
        'path': path,
        'source': image.filePath != null ? 'folder' : 'task-file',
        'listIndex': image.listIndex ?? (startIndex + index),
        'listName': image.listName,
        'listComment': image.listComment,
        'group': image.group,
        'task': image.task,
        'fileName': image.name,
        'note': image.note,
      });
    }
    final tempDir = await _ensureTempDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final recordsFile = File(
      '${tempDir.path}${Platform.pathSeparator}records_$stamp.json',
    );
    await recordsFile.writeAsString(jsonEncode(materialized));
    return recordsFile;
  }

  /// 再展開の差分を返す。[resetManual] のときは手で固定した文章や拡大範囲も戻す。
  Future<Map<String, dynamic>?> previewReexpand({
    bool preserveExisting = false,
    bool resetManual = false,
  }) async {
    File? records;
    try {
      await _state.flushSlideEdit();
      final images = _state.includedLibraryImages;
      if (_state.totalLibraryImages > 0 && images.isEmpty)
        throw FormatException(_l.selectImages);
      if (images.isNotEmpty) records = await _libraryRecords(images, 1);
      final res = await reportSession.run(
        _requirePython(_state.projectDirectory!),
        [
          'expand-slides',
          _state.projectPath!,
          '--preview',
          if (preserveExisting)
            '--preserve-existing'
          else if (resetManual)
            '--overwrite-labels',
          if (records != null) ...['--preview-records', records.path],
        ],
      );
      _throwOnError(res, _l.cannotExpand);
      return jsonDecode(res.stdout.toString()) as Map<String, dynamic>;
    } catch (error) {
      _state.setError(error.toString());
      return null;
    } finally {
      if (records != null && await records.exists()) await records.delete();
    }
  }

  /// チェックが入っている画像だけを登録してから展開する。
  Future<void> expandUsingLibrary({
    int? rangeTo,
    bool preserveExisting = false,
    bool resetManual = false,
  }) async {
    final included = _state.includedLibraryImages;
    if (_state.totalLibraryImages > 0 && included.isEmpty) {
      _state.setError(_l.selectImages);
      return;
    }
    final initialProject = _state.projectPath;
    try {
      await _state.flushSlideEdit();
    } catch (exc) {
      _state.setError(exc.toString());
      return;
    }
    if (_state.projectPath != initialProject) return;
    if (included.isNotEmpty) {
      final registered = await registerLibrary(
        images: included,
        replace: !preserveExisting,
        keepBindings: !preserveExisting,
      );
      if (!registered) return;
    }
    final assetIds = preserveExisting && included.isNotEmpty
        ? _assetIdsForLibraryImages(included).toList()
        : null;
    if (assetIds != null && assetIds.isEmpty) {
      _state.setError(_l.cannotRegisterAsAsset);
      return;
    }
    await expand(
      rangeTo: rangeTo,
      preserveExisting: preserveExisting,
      resetManual: resetManual,
      assetIds: assetIds,
    );
  }

  Future<void> setHeading({
    required String frameId,
    required String text,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      heading: (frameId, text),
    );
  }

  Future<void> setHeadingPlace({
    required String frameId,
    required String place,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      headingPlace: (frameId, place),
    );
  }

  Future<void> setCaptionPlace(String place) async {
    await editSlide(
      slideId: _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      captionPlace: place,
    );
  }

  Future<void> setCaptionShown(bool shown) async {
    await editSlide(
      slideId: _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      captionShown: shown,
    );
  }

  Future<void> setCaptionHeight(double height, {String? slideId}) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      captionHeight: height,
    );
  }

  Future<void> setHeadingSize({
    required String frameId,
    required double size,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      headingSize: (frameId, size),
    );
  }

  Future<void> setTextSize({
    required String textId,
    required double size,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      textSize: (textId, size),
    );
  }

  Future<void> addFreeText({String? text, String? slideId}) async {
    final project = _state.projectPath;
    final before = {
      for (final element in _state.result?.elements ?? const [])
        element.elementId,
    };
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      addText: true,
      newText: text ?? _l.textLabel,
    );
    if (_state.projectPath != project) return;
    // 追加したテキストを選び、すぐ本文と差し込み記号を編集できるようにする。
    for (final element in _state.result?.elements ?? const []) {
      if (element.kind == 'text' &&
          element.roleId == 'note' &&
          !before.contains(element.elementId)) {
        _state.selectFrame(element.elementId);
        break;
      }
    }
  }

  Future<void> moveFreeText({
    required String textId,
    required double x,
    required double y,
    required double width,
    required double height,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      textBox: (textId, x, y, width, height),
    );
  }

  Future<void> deleteFreeText({required String textId, String? slideId}) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      removeText: textId,
    );
    _state.selectFrame(null);
  }

  Future<void> setFreeText({
    required String textId,
    required String text,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      textBody: (textId, text),
    );
  }

  Future<void> setTextBorder({
    required String textId,
    required String color,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      textBorder: (textId, color),
    );
  }

  Future<void> setTextColor({
    required String textId,
    required String color,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      textColor: (textId, color),
    );
  }

  Future<void> setZoomColor({
    required String zoomFrameId,
    required String color,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      zoomColor: (zoomFrameId, color),
    );
  }

  /// 展開後に 1 枚目の編集へ戻る。画像一覧がメモリから落ちていれば素材から戻す。
  Future<void> returnToMaster() async {
    restoreLibraryFromProject();
    _state.reach(WorkflowStep.master);
    _state.setStep(WorkflowStep.master);
    final id = _firstSlideId();
    if (id == null || id.isEmpty) return;
    await activateSlide(id);
  }

  /// トレイが空のとき、保存した画像ソースまたは登録済み素材から一覧を作り直す。
  void restoreLibraryFromProject() {
    if (_state.librarySources.isNotEmpty) return;
    final projectJson = _state.projectJson;
    final directory = _state.projectDirectory;
    if (projectJson == null || directory == null) return;
    try {
      final decoded = decodeProjectJson(projectJson);
      final saved = decoded is Map ? decoded['imageLibrary'] : null;
      if (saved is Map) {
        _state.restoreLibrarySources(decodeLibrary(saved, directory));
        return;
      }
      final source = librarySourceFromProject(
        projectJson: projectJson,
        projectDirectory: directory,
      );
      if (source == null) return;
      _state.restoreLibrarySources([source]);
    } on FormatException {
      return;
    }
  }

  void _restoreLibraryAfterHistory() {
    if (!reportSession.imageLibraryChanged) return;
    final directory = _state.projectDirectory;
    if (directory == null) return;
    final saved = reportSession.restoredImageLibrary;
    if (saved != null) {
      _state.restoreLibrarySources(
        decodeLibrary(saved, directory, existing: _state.librarySources),
      );
      return;
    }
    final projectJson = _state.projectJson;
    final source = projectJson == null
        ? null
        : librarySourceFromProject(
            projectJson: projectJson,
            projectDirectory: directory,
          );
    _state.restoreLibrarySources(source == null ? [] : [source]);
  }

  /// 現在のテンプレートとソースを使って N 枚のスライドへ展開する。
  Future<void> expand({
    int? rangeTo,
    bool preserveExisting = false,
    bool resetManual = false,
    List<String>? assetIds,
  }) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.expandingSlides);
    try {
      await _state.flushSlideEdit();
      final res = await reportSession.run(python, [
        'expand-slides',
        projectPath,
        if (rangeTo != null) ...['--range-to', rangeTo.toString()],
        if (preserveExisting)
          '--preserve-existing'
        else if (resetManual)
          '--overwrite-labels',
        for (final id in assetIds ?? const <String>[]) ...['--asset-id', id],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotExpand);
      if (!preserveExisting) _state.clearSlidePresets();
      await _refresh();
      _state.reach(WorkflowStep.expand);
      _state.setStep(WorkflowStep.expand);
      _state.selectSlide(_activeSlideId());
      _state.setStatus(_l.expandedSlides(_state.slideCount));
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// タイムラインで選んだスライドを、表示中のレイアウトにする。
  Future<void> activateSlide(String slideId) async {
    if (!_state.hasOpenProject || slideId.isEmpty) return;
    try {
      await _flushPendingGeometryNow();
      await _state.flushSlideEdit();
    } catch (_) {
      return;
    }
    if (_state.selectedSlideId == slideId && _state.result != null) {
      final current = _activeSlideId();
      if (current == null || current == slideId) return;
    }
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setStatus(_l.showingSlide);
    try {
      final res = await reportSession.run(python, [
        'activate-slide',
        projectPath,
        slideId,
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotShowSlide);
      final project = reportSession.projectDocument;
      if (project != null) {
        project['activeSlideId'] = slideId;
        reportSession.invalidateProjectJsonCache();
      }
      _state.selectSlide(slideId);
      await _refresh();
      _state.setStatus(null);
    } catch (exc) {
      _state.setError(exc.toString());
    }
  }

  /// スライドを index（0 始まり）の位置へ移す。
  Future<void> moveSlide(String slideId, int index) =>
      _slideOperation(['move-slide', _state.projectPath!, slideId, '$index']);

  /// スライドを手動ページとして直後へ複製する。
  Future<void> duplicateSlide(String slideId) =>
      _slideOperation(['duplicate-slide', _state.projectPath!, slideId]);

  /// 直後に空のページ（manual）か区切りページ（section）を足す。
  Future<void> addSlideAfter(String slideId, String kind) => _slideOperation([
    'add-slide',
    _state.projectPath!,
    '--after',
    slideId,
    '--kind',
    kind,
  ]);

  Future<void> removeSlide(String slideId) =>
      _slideOperation(['remove-slide', _state.projectPath!, slideId]);

  Future<void> _slideOperation(List<String> args) async {
    if (!_state.hasOpenProject) return;
    try {
      await _flushPendingGeometryNow();
      await _state.flushSlideEdit();
      final res = await reportSession.run(
        _requirePython(_state.projectDirectory!),
        [...args, '--layout', _state.layoutPath!, '--pptx', _state.pptxPath!],
      );
      _throwOnError(res, _l.cannotUpdateSlide);
      await _refresh();
      _state.selectSlide(_activeSlideId());
    } catch (exc) {
      _state.setError(exc.toString());
    }
  }

  /// スライド一覧の縮小図。読み取りのみで、プロジェクトは変えない。
  Future<List<Map<String, dynamic>>?> loadThumbnails() async {
    if (!_state.hasOpenProject) return null;
    try {
      final result = await reportSession.run(
        _requirePython(_state.projectDirectory!),
        ['slide-thumbnails'],
      );
      if (result.exitCode != 0) return null;
      return (jsonDecode(result.stdout as String) as List)
          .cast<Map<String, dynamic>>();
    } catch (_) {
      return null;
    }
  }

  /// 画像ごとの判定を保存する。
  Future<void> setAssetMeta({
    required String assetId,
    required String verdict,
  }) async {
    if (!_state.hasOpenProject || assetId.isEmpty) return;
    final projectPath = _state.projectPath!;
    try {
      final res = await reportSession
          .run(_requirePython(_state.projectDirectory!), [
            'set-asset-meta',
            projectPath,
            assetId,
            '--verdict',
            verdict,
            '--layout',
            _state.layoutPath!,
            '--pptx',
            _state.pptxPath!,
          ]);
      _throwOnError(res, _l.cannotUpdateSlide);
      await _refresh();
    } catch (exc) {
      _state.setError(exc.toString());
    }
  }

  /// 特定スライドの要素（タイトル / 説明 / 画像 / 役割）を更新する。
  Future<void> editSlide({
    required String slideId,
    String? title,
    String? caption,
    (String frameId, String assetId)? bind,
    String? unbind,
    (String frameId, String role)? role,
    (String zoomFrameId, String sourceFrameId)? zoomFrom,
    (String zoomFrameId, double x, double y, double width, double height)?
    zoomRect,
    (String frameId, String text)? heading,
    (String frameId, String place)? headingPlace,
    (String frameId, double size)? headingSize,
    String? captionPlace,
    bool? captionShown,
    double? captionHeight,
    (String textId, double size)? textSize,
    bool addText = false,
    String? newText,
    (String textId, double x, double y, double width, double height)? textBox,
    (String textId, String text)? textBody,
    (String textId, String color)? textBorder,
    (String textId, String color)? textColor,
    (String zoomFrameId, String color)? zoomColor,
    String? removeText,
    List<String> unlock = const [],
    bool? allSlides,
    bool propagateError = false,
    bool flushGeometry = true,
  }) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    // 同じ型の全スライドへ書けるのは、タイトル・見解・見出し・拡大範囲と線色。
    final scoped =
        title != null ||
        caption != null ||
        heading != null ||
        headingPlace != null ||
        headingSize != null ||
        zoomRect != null ||
        zoomColor != null;
    // [allSlides] を渡したときは、編集範囲の切り替えより優先する。
    final everySlide =
        scoped &&
        (allSlides ??
            (_state.editAllSlides &&
                _state.step == WorkflowStep.expand &&
                _state.slideCount > 1));
    final heavy =
        bind != null ||
        unbind != null ||
        addText ||
        removeText != null ||
        role != null ||
        zoomFrom != null ||
        everySlide;
    if (heavy) {
      _state.setBusy(true, status: _l.updatingSlide);
    } else {
      _state.setStatus(_l.updatingSlide);
    }
    try {
      if (flushGeometry) await _flushPendingGeometryNow();
      final res = await reportSession.run(python, [
        'edit-slide',
        projectPath,
        '--slide',
        slideId,
        if (title != null) ...['--title', title],
        if (caption != null) ...['--caption', caption],
        if (bind != null) ...['--bind', bind.$1, bind.$2],
        if (unbind != null) ...['--unbind', unbind],
        if (role != null) ...['--role', role.$1, role.$2],
        if (zoomFrom != null) ...['--zoom-from', zoomFrom.$1, zoomFrom.$2],
        if (zoomRect != null) ...[
          '--zoom-rect',
          zoomRect.$1,
          zoomRect.$2.toStringAsFixed(6),
          zoomRect.$3.toStringAsFixed(6),
          zoomRect.$4.toStringAsFixed(6),
          zoomRect.$5.toStringAsFixed(6),
        ],
        if (heading != null) ...['--heading', heading.$1, heading.$2],
        if (headingPlace != null) ...[
          '--heading-place',
          headingPlace.$1,
          headingPlace.$2,
        ],
        if (headingSize != null) ...[
          '--heading-size',
          headingSize.$1,
          headingSize.$2.round().toString(),
        ],
        if (captionPlace != null) ...['--caption-place', captionPlace],
        if (captionShown != null) ...[
          '--caption-use',
          captionShown ? 'on' : 'off',
        ],
        if (captionHeight != null) ...[
          '--caption-height',
          captionHeight.toStringAsFixed(1),
        ],
        if (textSize != null) ...[
          '--text-size',
          textSize.$1,
          textSize.$2.round().toString(),
        ],
        if (addText) ...['--add-text', '--text', newText ?? _l.textLabel],
        if (textBox != null) ...[
          '--text-box',
          textBox.$1,
          textBox.$2.toStringAsFixed(2),
          textBox.$3.toStringAsFixed(2),
          textBox.$4.toStringAsFixed(2),
          textBox.$5.toStringAsFixed(2),
        ],
        if (textBody != null) ...['--text-body', textBody.$1, textBody.$2],
        if (textBorder != null) ...[
          '--text-border',
          textBorder.$1,
          textBorder.$2,
        ],
        if (textColor != null) ...['--text-color', textColor.$1, textColor.$2],
        if (zoomColor != null) ...['--zoom-color', zoomColor.$1, zoomColor.$2],
        if (removeText != null) ...['--remove-text', removeText],
        for (final target in unlock) ...['--unlock', target],
        if (everySlide) ...['--scope', 'layout'],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotUpdateSlide);
      await _refresh();
      if (!heavy) _state.setStatus(null);
    } catch (exc) {
      _state.setError(exc.toString());
      if (propagateError) rethrow;
    } finally {
      if (heavy) _state.setBusy(false);
    }
  }

  /// 手修正の固定を外し、テンプレートや 1 枚目の設定へ戻す。
  ///
  /// [target] は `title`、`caption`、`text:ID`、`heading:FRAME`、`zoom:ZOOM`。
  Future<void> unlockManual({
    required String slideId,
    required String target,
  }) async {
    await _state.flushSlideEdit();
    await editSlide(slideId: slideId, unlock: [target]);
  }

  /// 画像を、親の並びの中の 0〜1 の矩形へ合わせる。
  Future<void> resizeFrame({
    required String frameId,
    required double x,
    required double y,
    required double width,
    required double height,
    String? slideId,
  }) async {
    if (!_state.hasOpenProject) return;
    _scheduleGeometry(
      _PendingGeometry.resize(
        frameId: frameId,
        x: x,
        y: y,
        width: width,
        height: height,
        slideId: slideId,
      ),
    );
  }

  /// 拡大範囲を、元画像に対する 0〜1 の矩形で置き換える。
  Future<void> moveZoomRegion({
    required String zoomFrameId,
    required double x,
    required double y,
    required double width,
    required double height,
    String? slideId,
  }) async {
    if (!_state.hasOpenProject) return;
    _scheduleGeometry(
      _PendingGeometry.zoom(
        zoomFrameId: zoomFrameId,
        x: x,
        y: y,
        width: width,
        height: height,
        slideId:
            slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      ),
    );
  }

  void _scheduleGeometry(_PendingGeometry next) {
    _pendingGeometry = next;
    _geometryDebounce?.cancel();
    _geometryDebounce = Timer(const Duration(milliseconds: 300), () {
      final pending = _pendingGeometry;
      _pendingGeometry = null;
      if (pending == null) return;
      unawaited(_flushGeometry(pending));
    });
  }

  Future<void> _flushPendingGeometryNow() async {
    _geometryDebounce?.cancel();
    _geometryDebounce = null;
    final pending = _pendingGeometry;
    _pendingGeometry = null;
    if (pending != null) await _flushGeometry(pending);
  }

  Future<void> _flushGeometry(_PendingGeometry pending) async {
    if (!_state.hasOpenProject) return;
    if (pending.isZoom) {
      await editSlide(
        slideId: pending.slideId ?? 'slide-1',
        zoomRect: (
          pending.frameId,
          pending.x,
          pending.y,
          pending.width,
          pending.height,
        ),
        flushGeometry: false,
      );
      return;
    }
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    // 全スライドを選んでいるときは、型そのものの枠の大きさを変える。
    final allSlides =
        _state.editAllSlides &&
        _state.step == WorkflowStep.expand &&
        _state.slideCount > 1;
    _state.setStatus(_l.updatingImageSize);
    try {
      final res = await reportSession.run(python, [
        'resize-frame',
        projectPath,
        pending.frameId,
        pending.x.toStringAsFixed(6),
        pending.y.toStringAsFixed(6),
        pending.width.toStringAsFixed(6),
        pending.height.toStringAsFixed(6),
        if (!allSlides &&
            pending.slideId != null &&
            pending.slideId!.isNotEmpty) ...[
          '--slide',
          pending.slideId!,
        ],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotChangeImageSize);
      await _refresh();
      _state.setStatus(null);
    } catch (exc) {
      _state.setError(exc.toString());
    }
  }

  /// 選択した画像枠だけを自動配置へ戻す。
  Future<void> resetImagePlacement({
    required String frameId,
    String? slideId,
  }) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    await _flushPendingGeometryNow();
    await _state.flushSlideEdit();
    if (_state.projectPath != projectPath) {
      throw const FormatException('プロジェクトが切り替わりました');
    }
    final python = _requirePython(_state.projectDirectory!);
    final res = await reportSession.run(python, [
      'reset-image-placement',
      projectPath,
      frameId,
      if (slideId != null && slideId.isNotEmpty) ...['--slide', slideId],
    ]);
    await _refresh();
    _throwOnError(res, '画像の配置を初期化できませんでした');
  }

  /// 拡大枠が、どの画像枠を拡大するかを決める。
  Future<void> linkZoomSource({
    required String zoomFrameId,
    required String sourceFrameId,
    String? slideId,
  }) async {
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      zoomFrom: (zoomFrameId, sourceFrameId),
    );
  }

  /// 入力中の内容を確定させずに、全ページの収まりを確認する。
  Future<Map<String, dynamic>> checkPageFit() async {
    if (!_state.hasOpenProject) {
      throw const FormatException('プロジェクトを開いていません');
    }
    return reportSession.textFormat({
      'action': 'check',
      'project': _state.projectPath!,
    });
  }

  Future<Map<String, dynamic>> textFormat(Map<String, Object?> request) async {
    if (!_state.hasOpenProject) {
      throw const FormatException('プロジェクトを開いていません');
    }
    final project = _state.projectPath!;
    await _flushPendingGeometryNow();
    await _state.flushSlideEdit();
    if (_state.projectPath != project) {
      throw const FormatException('プロジェクトが切り替わりました');
    }
    try {
      final data = await reportSession.textFormat({
        ...request,
        'project': project,
      });
      if (request['action'] != 'check' &&
          data['needsConfirmation'] != true &&
          request['dryRun'] != true) {
        await _refresh();
      }
      return data;
    } catch (_) {
      await _refresh();
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>?> checkExport() async {
    if (!_state.hasOpenProject) return null;
    try {
      await _flushPendingGeometryNow();
      await _state.flushSlideEdit();
      // セッション内 check-export: 配置キャッシュを埋め、直後の save(export) と共有する。
      final result = await reportSession.run(
        _requirePython(_state.projectDirectory!),
        ['check-export'],
      );
      _throwOnError(result, _l.cannotExportPptx);
      return (jsonDecode(result.stdout as String) as List)
          .cast<Map<String, dynamic>>();
    } catch (error) {
      _state.setError(error.toString());
      return null;
    }
  }

  /// 指定パスへ PPTX を書き出す。
  Future<void> exportPptx(String destination) async {
    if (!_state.hasOpenProject) return;
    _state.setBusy(true, status: _l.exportingPptx);
    try {
      await _state.flushSlideEdit();
      await _syncImportedLibraryPaths();
      final base = _state.evaluationReportPath;
      await reportSession.save(export: destination, base: base);
      await _refresh();
      _state.setStatus(_l.exportedPptx(destination));
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// トレイを空にし、レイアウトへ配置済みの画像も枠から外す。
  Future<void> clearTray() async {
    final images = [
      for (final source in _state.librarySources)
        for (final group in source.groups)
          for (final image in group.images) image,
    ];
    await _removeWithLibrary(images, _state.clearLibrary);
  }

  /// 一覧から画像を外し、レイアウト上でその画像を使っている枠の割当も解除する。
  Future<void> removeLibraryImage(String imageId) async {
    final image = _state.libraryImageById(imageId);
    if (image == null) return;
    await _removeWithLibrary([image], () => _state.removeLibraryImage(imageId));
  }

  Future<bool> removeLibraryImages(Set<String> imageIds) async {
    final images = [
      for (final source in _state.librarySources)
        for (final group in source.groups)
          for (final image in group.images)
            if (imageIds.contains(image.id)) image,
    ];
    if (images.isEmpty) return true;
    return _removeWithLibrary(images, () {
      _state.replaceLibrarySources(_state.libraryWithoutImages(imageIds));
    });
  }

  /// 削除対象が使われているスライドの数。判定できない場合は null。
  int? libraryRemovalSlideCount(Set<String> imageIds) {
    try {
      final images = [
        for (final source in _state.librarySources)
          for (final group in source.groups)
            for (final image in group.images)
              if (imageIds.contains(image.id)) image,
      ];
      return _bindingsUsingAssets(
        _assetIdsForLibraryImages(images),
      ).map((target) => target.slideId).toSet().length;
    } on Object {
      return null;
    }
  }

  /// 一覧からの削除とスライドの割当解除を、1回の取り消し操作にまとめる。
  Future<bool> _removeWithLibrary(
    List<LibraryImage> images,
    void Function() remove,
  ) async {
    final project = _state.projectPath;
    if (project == null || _libraryProject != project) {
      if (!await _unbindLibraryImages(images)) return false;
      remove();
      return true;
    }
    try {
      await _state.flushSlideEdit();
      await _flushLibrary();
      if (_state.projectPath != project) return false;
      final targets = _bindingsUsingAssets(_assetIdsForLibraryImages(images));
      if (targets.isEmpty) {
        remove();
        return true;
      }
      _state.setBusy(true, status: _l.updatingSlide);
      final before = _encodeCurrentLibrary();
      final next = _state.calculateLibraryChange(remove);
      await reportSession.updateLibrary(
        projectPath: project,
        library: _encodeCurrentLibrary(next),
        before: before,
        unbind: [
          for (final target in targets)
            [target.slideId, target.frameId, target.assetId],
        ],
      );
      if (_state.projectPath != project) return false;
      _state.restoreLibrarySources(next);
      await _refresh();
      if (targets.any(
        (target) =>
            target.frameId == _state.selectedFrameId &&
            target.slideId == (_state.selectedSlideId ?? _firstSlideId()),
      )) {
        _state.selectFrame(null);
      }
      return true;
    } catch (exc) {
      _state.setError(exc.toString());
      return false;
    } finally {
      if (_state.projectPath == project && _state.busy) {
        _state.setBusy(false);
      }
    }
  }

  /// VTV ソースなど、一覧のソースごと外す。1 枚目を含む全スライドの割当も外す。
  Future<void> removeLibrarySource(String sourceId) async {
    LibrarySource? source;
    for (final item in _state.librarySources) {
      if (item.id == sourceId) {
        source = item;
        break;
      }
    }
    if (source == null) return;
    final images = [
      for (final group in source.groups)
        for (final image in group.images) image,
    ];
    await _removeWithLibrary(
      images,
      () => _state.removeLibrarySource(sourceId),
    );
  }

  /// ライブラリ画像に対応する素材を、全スライドの画像枠から外す。
  Future<bool> _unbindLibraryImages(List<LibraryImage> images) async {
    if (!_state.hasOpenProject || images.isEmpty) return true;
    final projectPath = _state.projectPath!;
    try {
      final targets = _bindingsUsingAssets(_assetIdsForLibraryImages(images));
      if (targets.isEmpty) return true;
      final python = _requirePython(_state.projectDirectory!);
      _state.setBusy(true, status: _l.updatingSlide);
      final res = await reportSession.run(python, [
        'edit-slide',
        projectPath,
        for (final target in targets) ...[
          '--unbind-target',
          target.slideId,
          target.frameId,
          target.assetId,
        ],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotUpdateSlide);
      if (projectPath != _state.projectPath) return false;
      await _refresh();
      if (projectPath != _state.projectPath) return false;
      if (targets.any(
        (target) =>
            target.frameId == _state.selectedFrameId &&
            target.slideId == (_state.selectedSlideId ?? _firstSlideId()),
      )) {
        _state.selectFrame(null);
      }
      return true;
    } catch (exc) {
      _state.setError(exc.toString());
      return false;
    } finally {
      if (projectPath == _state.projectPath) _state.setBusy(false);
    }
  }

  Set<String> _assetIdsForLibraryImages(List<LibraryImage> images) {
    final json = _state.projectJson;
    final directory = _state.projectDirectory;
    if (json == null || directory == null) return {};
    final decoded = decodeProjectJson(json);
    if (decoded is! Map || decoded['assets'] is! List) return {};
    final base = Directory(directory).absolute.uri;
    String canonical(String path) {
      final uri = base
          .resolveUri(Uri.file(path, windows: Platform.isWindows))
          .normalizePath();
      return Platform.isWindows ? uri.toString().toLowerCase() : uri.toString();
    }

    final byPath = <String, List<String>>{};
    final byId = <String, String>{};
    for (final asset in (decoded['assets'] as List).whereType<Map>()) {
      final path = asset['path'];
      final id = asset['id'];
      if (path is String && id is String) {
        final key = canonical(path);
        (byPath[key] ??= []).add(id);
        byId[id] = key;
      }
    }
    final ids = <String>{};
    for (final image in images) {
      final recorded =
          _registeredIds[(_state.projectPath ?? '', image.id)] ?? image.assetId;
      final target =
          image.filePath ??
          _importedPaths[(_state.projectPath ?? '', image.id)] ??
          image.importedPath;
      if (recorded != null && recorded.isNotEmpty) {
        // 同名ファイルや、再登録で変わった素材 ID を取り違えない。
        if (target == null) {
          ids.add(recorded);
          continue;
        }
        final recordedPath = byId[recorded];
        if (recordedPath != null && recordedPath == canonical(target)) {
          ids.add(recorded);
          continue;
        }
        final matching = byPath[canonical(target)] ?? const <String>[];
        if (matching.isEmpty && recordedPath != null) {
          // パス表記だけが異なる既存素材は、従来どおり記録された ID を使う。
          ids.add(recorded);
          continue;
        }
      }
      if (target == null) continue;
      final candidates = byPath[canonical(target)] ?? const [];
      if (candidates.length == 1) {
        ids.add(candidates.single);
      } else if (candidates.length > 1) {
        throw FormatException('同じパスの素材が複数あります。登録済みの素材一覧から選択してください。');
      }
    }
    return ids;
  }

  List<({String slideId, String frameId, String assetId})> _bindingsUsingAssets(
    Set<String> assetIds,
  ) {
    final out = <({String slideId, String frameId, String assetId})>[];
    final seen = <String>{};
    void add(String slideId, String frameId, String assetId) {
      final key = '$slideId::$frameId';
      if (seen.add(key)) {
        out.add((slideId: slideId, frameId: frameId, assetId: assetId));
      }
    }

    final json = _state.projectJson;
    if (json != null) {
      final decoded = decodeProjectJson(json);
      if (decoded is Map) {
        final slides = decoded['slides'];
        if (slides is List) {
          for (final raw in slides) {
            if (raw is! Map) continue;
            final slideId = raw['id']?.toString();
            final slide = raw['slide'];
            if (slideId == null || slide is! Map) continue;
            final bindings = slide['bindings'];
            if (bindings is! List) continue;
            for (final binding in bindings) {
              if (binding is! Map) continue;
              final assetId = binding['assetId']?.toString();
              final frameId = binding['elementId']?.toString();
              if (frameId == null || frameId.isEmpty) continue;
              if (assetId != null && assetIds.contains(assetId)) {
                add(slideId, frameId, assetId);
              }
            }
          }
        }
        final single = decoded['slide'];
        if ((slides is! List || slides.isEmpty) && single is Map) {
          final slideId =
              single['id']?.toString() ?? _firstSlideId() ?? 'slide-1';
          final bindings = single['bindings'];
          if (bindings is List) {
            for (final binding in bindings) {
              if (binding is! Map) continue;
              final assetId = binding['assetId']?.toString();
              final frameId = binding['elementId']?.toString();
              if (frameId == null || frameId.isEmpty) continue;
              if (assetId != null && assetIds.contains(assetId)) {
                add(slideId, frameId, assetId);
              }
            }
          }
        }
      }
    }

    return out;
  }

  /// 画像 1 枚を特定の画像枠へ割り当てる。マスター / 展開どちらでも使う。
  ///
  /// トレイの画像がまだ素材として登録されていない場合は、まずその 1 枚だけを
  /// 追記モード (`--replace` なし) で登録してから割り当てる。これにより
  /// 「取り込み → ドラッグ」の操作だけで配置が完結する。
  Future<void> assignLibraryImage({
    required String frameId,
    required LibraryImage image,
    String? slideId,
  }) async {
    if (!_state.hasOpenProject) return;
    String? assetId;
    try {
      assetId = _findAssetIdForPath(image);
    } on FormatException catch (error) {
      _state.setError(error.message);
      return;
    }
    if (assetId == null) {
      final registered = await registerLibrary(images: [image], replace: false);
      if (!registered) return;
      assetId = _findAssetIdForPath(image);
    }
    if (assetId == null) {
      _state.setError(_l.cannotRegisterAsAsset);
      return;
    }
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      bind: (frameId, assetId),
    );
  }

  Map<String, dynamic>? _lastLayoutDocument;
  LayoutResult? _lastLayout;
  String? _lastLayoutProject;

  Future<void> _refresh() async {
    LayoutResult? layout;
    final layoutDocument = reportSession.layoutDocument;
    if (layoutDocument != null) {
      try {
        if (_lastLayout != null &&
            _lastLayoutProject == _state.projectPath &&
            _state.result != null &&
            identical(_state.result, _lastLayout) &&
            _sameDocument(_lastLayoutDocument, layoutDocument)) {
          layout = _lastLayout;
        } else {
          layout = LayoutResult.fromJson(layoutDocument);
        }
        _lastLayoutDocument = layoutDocument;
        _lastLayout = layout;
        _lastLayoutProject = _state.projectPath;
      } on FormatException {
        layout = null;
        _lastLayoutDocument = null;
        _lastLayout = null;
      }
    }
    var projectJson = reportSession.projectJson;
    final previousJson = _state.projectJson;
    if (projectJson != null &&
        previousJson != null &&
        projectJson == previousJson) {
      projectJson = previousJson;
    }
    _state.updateDocuments(
      layout: layout,
      project: reportSession.projectDocument,
      projectJson: projectJson,
    );
    _state.setHistory(
      canUndo: reportSession.canUndo,
      canRedo: reportSession.canRedo,
    );
    refreshIssueSummary();
  }

  /// タイムライン用の書き出し不足サマリ。UI 状態は変えず check-export だけ走らせる。
  void refreshIssueSummary() {
    _issueSummaryDebounce?.cancel();
    if (!_state.hasOpenProject || _state.step != WorkflowStep.expand) {
      _state.setIssueSummary(byPage: {}, total: 0, issues: const []);
      return;
    }
    if (_state.busy || _state.hasPendingSlideEdit) {
      _issueSummaryDebounce = Timer(
        const Duration(milliseconds: 1500),
        refreshIssueSummary,
      );
      return;
    }
    _issueSummaryDebounce = Timer(
      const Duration(milliseconds: 1500),
      () => unawaited(_runIssueSummaryCheck()),
    );
  }

  Future<void> _runIssueSummaryCheck() async {
    if (!_state.hasOpenProject || _state.step != WorkflowStep.expand) return;
    if (_state.busy || _state.hasPendingSlideEdit) {
      refreshIssueSummary();
      return;
    }
    final checkedProject = _state.projectPath;
    final checkedJson = _state.projectJson;
    final issues = await _checkExportQuiet();
    if (issues == null) return;
    if (!_state.hasOpenProject || _state.step != WorkflowStep.expand) return;
    if (_state.projectPath != checkedProject ||
        _state.projectJson != checkedJson) {
      refreshIssueSummary();
      return;
    }
    final json = _state.projectJson;
    if (json == null) return;
    late final pages;
    try {
      pages = parseReportPages(json).pages;
    } on FormatException {
      return;
    }
    final byPage = <String, int>{};
    for (final issue in issues) {
      final pageNum = issue['page'];
      final index = pageNum is int
          ? pageNum
          : pageNum is num
          ? pageNum.toInt()
          : int.tryParse('$pageNum') ?? 0;
      if (index < 1 || index > pages.length) continue;
      final id = pages[index - 1].id;
      byPage[id] = (byPage[id] ?? 0) + 1;
    }
    _state.setIssueSummary(
      byPage: byPage,
      total: issues.length,
      issues: issues,
    );
  }

  Future<List<Map<String, dynamic>>?> _checkExportQuiet() async {
    if (!_state.hasOpenProject) return null;
    try {
      final result = await reportSession.run(
        _requirePython(_state.projectDirectory!),
        ['check-export'],
      );
      if (result.exitCode != 0) return null;
      return (jsonDecode(result.stdout as String) as List)
          .cast<Map<String, dynamic>>();
    } on Object {
      return null;
    }
  }

  void _throwOnError(ProcessResult res, String fallback) {
    if (res.exitCode == 0) return;
    final message = res.stderr.toString().trim();
    throw FormatException(message.isEmpty ? fallback : message);
  }

  String? _findAssetIdForPath(LibraryImage image) {
    final ids = _assetIdsForLibraryImages([image]);
    return ids.isEmpty ? null : ids.first;
  }

  int _maxListIndex() {
    final json = _state.projectJson;
    if (json == null) return 0;
    final decoded = decodeProjectJson(json);
    if (decoded is! Map) return 0;
    final assets = decoded['assets'];
    if (assets is! List) return 0;
    var max = 0;
    for (final raw in assets) {
      if (raw is! Map) continue;
      final value = raw['listIndex'];
      if (value is int && value > max) max = value;
      if (value is num && value > max) max = value.toInt();
    }
    return max;
  }

  String? _activeSlideId() {
    final json = _state.projectJson;
    if (json == null) return null;
    final decoded = decodeProjectJson(json);
    if (decoded is! Map) return null;
    final active = decoded['activeSlideId'];
    if (active != null) return active.toString();
    return _firstSlideId();
  }

  String? _firstSlideId() {
    final json = _state.projectJson;
    if (json == null) return null;
    final decoded = decodeProjectJson(json);
    if (decoded is! Map) return null;
    final slides = decoded['slides'];
    if (slides is List && slides.isNotEmpty) {
      final first = slides.first;
      if (first is Map && first['id'] != null) return first['id'].toString();
    }
    return decoded['slide']?['id']?.toString();
  }

  Future<Directory> _ensureTempDirectory() async {
    final existing = _tempDirectory;
    if (existing != null && await existing.exists()) return existing;
    final created = await Directory.systemTemp.createTemp('srb-');
    _tempDirectory = created;
    return created;
  }

  Future<String> _materialize(LibraryImage image) async {
    final path = image.filePath;
    if (path != null && await File(path).exists()) return path;
    final entry = image.archiveEntry;
    if (entry == null) {
      throw FormatException(_l.missingImageBody);
    }
    // タスクファイルの中の画像は、Zip から取り出して一時フォルダへ置く。
    final sources = _state.librarySources
        .where((source) => source.id == image.sourceId)
        .toList();
    if (sources.isEmpty) {
      throw FormatException(_l.missingSource);
    }
    final catalog = sources.first.zipCatalog;
    final extracted = image.importedPath;
    if (catalog == null &&
        extracted != null &&
        await File(extracted).exists()) {
      return extracted;
    }
    if (catalog == null) {
      throw FormatException(_l.missingTaskCatalog);
    }
    final key = (_state.projectPath!, image.id);
    final priorPath = _importedPaths[key] ?? image.importedPath;
    if (priorPath != null && await File(priorPath).exists()) return priorPath;
    final assets = Directory(
      _joinPath(_state.projectDirectory!, 'imported-images'),
    );
    final target = await materializeZipImage(assets, catalog, entry);
    _importedPaths[key] = target;
    _importedLibraryChanged = true;
    return target;
  }

  String _requirePython(String directory) {
    final python = pythonExecutableNearLayout(
      '$directory${Platform.pathSeparator}layout.json',
    );
    if (python == null) {
      throw FormatException(_l.missingVenv);
    }
    return python;
  }

  String _joinPath(String directory, String name) {
    final separator = Platform.pathSeparator;
    if (directory.endsWith(separator)) return '$directory$name';
    return '$directory$separator$name';
  }
}

bool _sameDocument(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) ||
          !_sameDocument(entry.value, b[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameDocument(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

class _PendingGeometry {
  _PendingGeometry.resize({
    required this.frameId,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.slideId,
  }) : isZoom = false;

  _PendingGeometry.zoom({
    required String zoomFrameId,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.slideId,
  }) : frameId = zoomFrameId,
       isZoom = true;

  final bool isZoom;
  final String frameId;
  final double x;
  final double y;
  final double width;
  final double height;
  final String? slideId;
}
