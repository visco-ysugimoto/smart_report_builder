import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/layout_result.dart';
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
  }

  final AppState _state;
  Directory? _tempDirectory;
  int _tempCounter = 0;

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
      final workspace = editorWorkspaceFor(reportDirectory);
      await rememberEvaluationDirectory(
        workspace: workspace,
        evaluationDirectory: reportDirectory,
      );
      await rememberEvaluationReport(
        workspace: workspace,
        reportPath: reportPath,
      );
      final projectFile = File(_joinPath(workspace, 'project.json'));
      final existingPaper = await readWorkspacePaper(workspace);
      if (await projectFile.exists() && existingPaper == _state.paper) {
        await openProject(projectFile.path);
        return;
      }
      await createProject(
        directory: workspace,
        paper: _state.paper,
        preset: _state.reportPreset,
        replace: await projectFile.exists(),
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
    try {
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
      restoreLibraryFromProject();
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
      _state.setBusy(false);
    }
  }

  Future<void> undo() async {
    if (!_state.hasOpenProject || _state.busy || !_state.canUndo) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.undoing);
    try {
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

  /// タイトル・見解のテンプレートを保存する。
  Future<void> setTemplates({String? title, String? caption}) async {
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
    try {
      final startIndex = replace ? 1 : (_maxListIndex() + 1);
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
      try {
        await recordsFile.delete();
      } on FileSystemException {
        // 一時ファイルの残存は致命ではない。
      }
      await _refresh();
      _state.setStatus(_l.registeredCount(images.length));
      return true;
    } catch (exc) {
      _state.setError(exc.toString());
      return false;
    } finally {
      _state.setBusy(false);
    }
  }

  /// チェックが入っている画像だけを登録してから展開する。
  Future<void> expandUsingLibrary({int? rangeTo}) async {
    final included = _state.includedLibraryImages;
    if (_state.totalLibraryImages > 0 && included.isEmpty) {
      _state.setError(_l.selectImages);
      return;
    }
    if (included.isNotEmpty) {
      final registered = await registerLibrary(
        images: included,
        replace: true,
        keepBindings: true,
      );
      if (!registered) return;
    }
    await expand(rangeTo: rangeTo);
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
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      addText: true,
      newText: text ?? _l.textLabel,
    );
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

  /// トレイが空のとき、登録済み素材から画像一覧を作り直す。
  void restoreLibraryFromProject() {
    if (_state.librarySources.isNotEmpty) return;
    final projectJson = _state.projectJson;
    final directory = _state.projectDirectory;
    if (projectJson == null || directory == null) return;
    try {
      final source = librarySourceFromProject(
        projectJson: projectJson,
        projectDirectory: directory,
      );
      if (source == null) return;
      _state.addLibrarySource(source);
    } on FormatException {
      return;
    }
  }

  /// 現在のテンプレートとソースを使って N 枚のスライドへ展開する。
  Future<void> expand({int? rangeTo}) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.expandingSlides);
    try {
      final res = await reportSession.run(python, [
        'expand-slides',
        projectPath,
        if (rangeTo != null) ...['--range-to', rangeTo.toString()],
        '--overwrite-labels',
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotExpand);
      _state.clearSlidePresets();
      await _refresh();
      _state.reach(WorkflowStep.expand);
      _state.setStep(WorkflowStep.expand);
      _state.selectSlide(_firstSlideId());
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
    if (_state.selectedSlideId == slideId && _state.result != null) {
      final current = _activeSlideId();
      if (current == null || current == slideId) return;
    }
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.showingSlide);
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
      _state.selectSlide(slideId);
      await _refresh();
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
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
  }) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.updatingSlide);
    try {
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
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotUpdateSlide);
      await _refresh();
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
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
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    _state.setBusy(true, status: _l.updatingImageSize);
    try {
      final res = await reportSession.run(python, [
        'resize-frame',
        projectPath,
        frameId,
        x.toStringAsFixed(6),
        y.toStringAsFixed(6),
        width.toStringAsFixed(6),
        height.toStringAsFixed(6),
        if (slideId != null && slideId.isNotEmpty) ...['--slide', slideId],
        '--layout',
        _state.layoutPath!,
        '--pptx',
        _state.pptxPath!,
      ]);
      _throwOnError(res, _l.cannotChangeImageSize);
      await _refresh();
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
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
    await editSlide(
      slideId:
          slideId ?? _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1',
      zoomRect: (zoomFrameId, x, y, width, height),
    );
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

  /// 指定パスへ PPTX を書き出す。
  Future<void> exportPptx(String destination) async {
    if (!_state.hasOpenProject) return;
    final projectPath = _state.projectPath!;
    final python = _requirePython(_state.projectDirectory!);
    // 保存と書き出しを続けて busy のままにする。途中で止まったように見えないようにする。
    _state.setBusy(true, status: _l.saving);
    try {
      await reportSession.save();
      await _refresh();
      _state.setBusy(true, status: _l.exportingPptx);
      final base = _state.evaluationReportPath;
      final res = await reportSession.run(python, [
        'save-pptx',
        projectPath,
        '--out',
        destination,
        if (base != null && File(base).existsSync()) ...['--base', base],
      ]);
      _throwOnError(res, _l.cannotExportPptx);
      _state.setStatus(_l.exportedPptx(destination));
    } catch (exc) {
      _state.setError(exc.toString());
    } finally {
      _state.setBusy(false);
    }
  }

  /// 一覧から画像を外し、レイアウト上でその画像を使っている枠の割当も解除する。
  Future<void> removeLibraryImage(String imageId) async {
    final image = _state.libraryImageById(imageId);
    if (image == null) return;
    await _unbindLibraryImages([image]);
    _state.removeLibraryImage(imageId);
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
    await _unbindLibraryImages(images);
    _state.removeLibrarySource(sourceId);
  }

  /// ライブラリ画像に対応する素材を、全スライドの画像枠から外す。
  Future<void> _unbindLibraryImages(List<LibraryImage> images) async {
    if (!_state.hasOpenProject || images.isEmpty) return;
    final assetIds = _assetIdsForLibraryImages(images);
    final targets = _bindingsUsingAssets(assetIds, images);
    // 1 枚目(マスター)を先に外す
    targets.sort((a, b) {
      final aFirst = a.slideId == _firstSlideId() ? 0 : 1;
      final bFirst = b.slideId == _firstSlideId() ? 0 : 1;
      return aFirst.compareTo(bFirst);
    });
    for (final target in targets) {
      await editSlide(slideId: target.slideId, unbind: target.frameId);
      if (_state.selectedFrameId == target.frameId) {
        _state.selectFrame(null);
      }
    }
  }

  Set<String> _assetIdsForLibraryImages(List<LibraryImage> images) {
    final ids = <String>{};
    for (final image in images) {
      for (final id in _findAllAssetIdsForImage(image)) {
        ids.add(id);
      }
    }
    return ids;
  }

  /// パス・ファイル名・listIndex で素材 ID を拾う(VTV は一時パスになるため名前照合もする)。
  List<String> _findAllAssetIdsForImage(LibraryImage image) {
    final json = _state.projectJson;
    if (json == null) return const [];
    final decoded = jsonDecode(json);
    if (decoded is! Map || decoded['assets'] is! List) return const [];
    final found = <String>[];
    final target = image.filePath?.replaceAll('\\', '/').toLowerCase();
    final targetName = (image.filePath != null
            ? image.filePath!.split(RegExp(r'[\\/]')).last
            : image.name)
        .toLowerCase();
    final name = image.name.toLowerCase();
    final stem = name.replaceAll(RegExp(r'\.[^.]+$'), '');
    for (final raw in decoded['assets'] as List) {
      if (raw is! Map) continue;
      final id = raw['id']?.toString();
      if (id == null || id.isEmpty) continue;
      final path = (raw['path'] ?? '').toString().replaceAll('\\', '/').toLowerCase();
      final file = (raw['fileName'] ?? '').toString().toLowerCase();
      final displayName = (raw['displayName'] ?? '').toString().toLowerCase();
      final listIndex = raw['listIndex'];
      var hit = false;
      if (target != null && path.isNotEmpty && path == target) hit = true;
      if (!hit && path.isNotEmpty && targetName.isNotEmpty) {
        if (path.endsWith('/$targetName') || path.endsWith(targetName)) {
          hit = true;
        }
      }
      if (!hit && (file == name || file == targetName)) hit = true;
      if (!hit &&
          (displayName == stem ||
              displayName == name ||
              displayName == targetName.replaceAll(RegExp(r'\.[^.]+$'), ''))) {
        hit = true;
      }
      if (!hit &&
          image.listIndex != null &&
          listIndex is num &&
          listIndex.toInt() == image.listIndex) {
        hit = true;
      }
      if (hit) found.add(id);
    }
    return found;
  }

  List<({String slideId, String frameId})> _bindingsUsingAssets(
    Set<String> assetIds,
    List<LibraryImage> images,
  ) {
    final out = <({String slideId, String frameId})>[];
    final seen = <String>{};
    void add(String slideId, String frameId) {
      final key = '$slideId::$frameId';
      if (seen.add(key)) {
        out.add((slideId: slideId, frameId: frameId));
      }
    }

    final json = _state.projectJson;
    if (json != null) {
      final decoded = jsonDecode(json);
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
                add(slideId, frameId);
              }
            }
          }
        }
        final single = decoded['slide'];
        if (single is Map) {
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
                add(slideId, frameId);
              }
            }
          }
        }
      }
    }

    // 素材 ID が取れないとき用: 表示中レイアウトのパス/名前照合
    final layout = _state.result;
    if (layout != null) {
      final slideId =
          _state.selectedSlideId ?? _firstSlideId() ?? 'slide-1';
      for (final element in layout.elements) {
        if (element.kind != 'image_frame' || element.fitMode != 'contain') {
          continue;
        }
        for (final image in images) {
          if (_assetMatchesLibraryImage(element.assetPath, image)) {
            add(slideId, element.elementId);
            break;
          }
        }
      }
    }
    return out;
  }

  bool _assetMatchesLibraryImage(String? assetPath, LibraryImage image) {
    if (assetPath == null || assetPath.isEmpty) return false;
    final normalizedAsset = assetPath.replaceAll('\\', '/').toLowerCase();
    final assetName = normalizedAsset.split('/').last;
    final filePath = image.filePath;
    if (filePath != null && filePath.isNotEmpty) {
      final normalizedFile = filePath.replaceAll('\\', '/').toLowerCase();
      final fileName = normalizedFile.split('/').last;
      if (normalizedAsset == normalizedFile ||
          normalizedAsset.endsWith('/$fileName') ||
          assetName == fileName) {
        return true;
      }
    }
    final name = image.name.toLowerCase();
    if (assetName == name) return true;
    final stem = name.replaceAll(RegExp(r'\.[^.]+$'), '');
    final assetStem = assetName.replaceAll(RegExp(r'\.[^.]+$'), '');
    return stem.isNotEmpty && stem == assetStem;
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
    var assetId = _findAssetIdForPath(image);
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

  Future<void> _refresh() async {
    final layoutJson = reportSession.layoutJson;
    final projectJson = reportSession.projectJson;
    LayoutResult? layout;
    if (layoutJson != null) {
      try {
        layout = parseLayoutResult(layoutJson);
      } on FormatException {
        layout = null;
      }
    }
    _state.updateDocuments(layout: layout, projectJson: projectJson);
    _state.setHistory(
      canUndo: reportSession.canUndo,
      canRedo: reportSession.canRedo,
    );
  }

  void _throwOnError(ProcessResult res, String fallback) {
    if (res.exitCode == 0) return;
    final message = res.stderr.toString().trim();
    throw FormatException(message.isEmpty ? fallback : message);
  }

  String? _findAssetIdForPath(LibraryImage image) {
    final ids = _findAllAssetIdsForImage(image);
    return ids.isEmpty ? null : ids.first;
  }

  int _maxListIndex() {
    final json = _state.projectJson;
    if (json == null) return 0;
    final decoded = jsonDecode(json);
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
    final decoded = jsonDecode(json);
    if (decoded is! Map) return null;
    final active = decoded['activeSlideId'];
    if (active != null) return active.toString();
    return _firstSlideId();
  }

  String? _firstSlideId() {
    final json = _state.projectJson;
    if (json == null) return null;
    final decoded = jsonDecode(json);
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
    if (catalog == null) {
      throw FormatException(_l.missingTaskCatalog);
    }
    final bytes = readZipEntryBytes(catalog, entry);
    final temp = await _ensureTempDirectory();
    _tempCounter += 1;
    final extension = image.name.contains('.')
        ? image.name.substring(image.name.lastIndexOf('.'))
        : '.bin';
    final counter = _tempCounter;
    final target = File(
      '${temp.path}${Platform.pathSeparator}img_$counter$extension',
    );
    await target.writeAsBytes(bytes);
    return target.path;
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
