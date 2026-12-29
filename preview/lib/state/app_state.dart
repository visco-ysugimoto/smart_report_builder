import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:smart_report_preview/evaluation_request.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/state/error_text.dart';
import 'package:smart_report_preview/state/library_selection.dart';

/// レポートを作る順。先のタブは、手前が終わるまで開かない。
enum WorkflowStep { start, documents, camera, master, expand }

/// 画像枠を選んだとき、画像本体かその見出しか。
enum SelectedPart { frame, heading }

/// プロジェクトの状態を 1 箇所に集める ChangeNotifier。
///
/// 画面間で同じ状態を共有し、Python IPC の結果を反映する。
/// UI 層はこのクラスをリッスンして再描画する。
class AppState extends ChangeNotifier {
  AppState();

  int _notificationBatchDepth = 0;
  bool _notificationPending = false;

  /// 読み込んだプロジェクトを反映する間は、途中の状態で画面を再描画しない。
  void beginNotificationBatch() {
    _notificationBatchDepth++;
  }

  void endNotificationBatch() {
    assert(_notificationBatchDepth > 0);
    _notificationBatchDepth--;
    if (_notificationBatchDepth == 0 && _notificationPending) {
      _notificationPending = false;
      super.notifyListeners();
    }
  }

  /// 画像一覧の変更を、編集セッションへ記録するための通知。
  void Function(List<LibrarySource> previous)? onLibraryChanged;
  List<LibrarySource> _observedLibrary = const [];
  int _libraryChangeDepth = 0;
  bool _libraryTrackingSuspended = false;

  void _trackLibraryChange() {
    if (_libraryChangeDepth > 0 ||
        listEquals(_observedLibrary, _librarySources)) {
      return;
    }
    final previous = _observedLibrary;
    _observedLibrary = List<LibrarySource>.of(_librarySources);
    if (!_libraryTrackingSuspended) onLibraryChanged?.call(previous);
  }

  /// 複数の変更を、1回で元に戻せる操作にまとめる。
  T groupLibraryChanges<T>(T Function() action) {
    _libraryChangeDepth++;
    try {
      return action();
    } finally {
      _libraryChangeDepth--;
      if (_libraryChangeDepth == 0) _trackLibraryChange();
    }
  }

  /// 保存データや履歴から戻すときは、新しい履歴を作らない。
  void restoreLibrarySources(List<LibrarySource> sources) {
    _librarySources
      ..clear()
      ..addAll(sources);
    _observedLibrary = List<LibrarySource>.of(_librarySources);
    final ids = <String>{
      for (final source in sources)
        for (final group in source.groups)
          for (final image in group.images) image.id,
    };
    final remaining = librarySelection.ids.where(ids.contains).toSet();
    if (_selectedLibraryImageId != null &&
        !ids.contains(_selectedLibraryImageId)) {
      _selectedLibraryImageId = remaining.isEmpty ? null : remaining.last;
    }
    librarySelection.set(remaining, anchor: _selectedLibraryImageId);
    notifyListeners();
  }

  bool _calculatingLibrary = false;

  /// 削除後の一覧を、画面や履歴を変えずに求める。
  List<LibrarySource> calculateLibraryChange(void Function() action) {
    final previous = List<LibrarySource>.of(_librarySources);
    final selected = _selectedLibraryImageId;
    final selection = Set<String>.of(librarySelection.ids);
    final anchor = librarySelection.anchor;
    _calculatingLibrary = true;
    _libraryChangeDepth++;
    try {
      action();
      return List<LibrarySource>.of(_librarySources);
    } finally {
      _librarySources
        ..clear()
        ..addAll(previous);
      _selectedLibraryImageId = selected;
      librarySelection.set(selection, anchor: anchor);
      _libraryChangeDepth--;
      _calculatingLibrary = false;
    }
  }

  @override
  void notifyListeners() {
    if (_calculatingLibrary) return;
    _trackLibraryChange();
    if (_notificationBatchDepth > 0) {
      _notificationPending = true;
      return;
    }
    super.notifyListeners();
  }

  Future<void> Function()? _pendingSlideEdit;
  Future<void> Function()? get pendingSlideEdit => _pendingSlideEdit;
  set pendingSlideEdit(Future<void> Function()? value) {
    final changed = (_pendingSlideEdit == null) != (value == null);
    _pendingSlideEdit = value;
    if (changed) notifyListeners();
  }

  Future<void>? _committingSlideEdit;
  Future<void> Function()? _pendingTemplateEdit;

  Future<void> Function()? get pendingTemplateEdit => _pendingTemplateEdit;
  set pendingTemplateEdit(Future<void> Function()? value) {
    final changed = (_pendingTemplateEdit == null) != (value == null);
    _pendingTemplateEdit = value;
    if (changed) notifyListeners();
  }

  bool get hasPendingSlideEdit =>
      pendingSlideEdit != null ||
      _pendingTemplateEdit != null ||
      _committingSlideEdit != null;

  Future<void> flushSlideEdit() async {
    while (true) {
      final running = _committingSlideEdit;
      if (running != null) {
        await running;
        continue;
      }
      final commit = _pendingTemplateEdit ?? pendingSlideEdit;
      if (commit == null) return;
      final operation = commit();
      _committingSlideEdit = operation;
      try {
        await operation;
      } finally {
        _committingSlideEdit = null;
      }
    }
  }

  int _sourceSerial = 0;
  String nextSourceId() {
    String id;
    do {
      id = 'src-${++_sourceSerial}';
    } while (_librarySources.any((source) => source.id == id));
    return id;
  }

  WorkflowStep _step = WorkflowStep.start;
  WorkflowStep _reached = WorkflowStep.start;
  String _paper = 'landscape';
  String _reportPreset = 'horizontal-2';
  EvaluationCase? _evaluationCase;
  String? _projectDirectory;
  String? _evaluationDirectory;
  String? _evaluationReportPath;
  String? _projectPath;
  String? _layoutPath;
  String? _pptxPath;
  LayoutResult? _result;
  String? _projectJson;
  bool _busy = false;
  bool _canUndo = false;
  bool _canRedo = false;
  String? _statusMessage;
  String? _errorMessage;
  String? _errorDetail;
  final List<LibrarySource> _librarySources = [];
  String? _selectedLibraryImageId;
  final LibrarySelection librarySelection = LibrarySelection();
  String? _selectedFrameId;
  final List<String> _selectedFrameIds = [];
  SelectedPart _selectedPart = SelectedPart.frame;
  String? _selectedSlideId;
  int _slideCount = 1;
  String _titleTemplate = '';
  String _captionTemplate = '';
  String _currentPreset = 'horizontal-2';
  final Map<String, String> _slidePresets = {};
  bool _editAllSlides = false;
  final Map<String, int> _issueCountByPage = {};
  int _issueTotal = 0;
  List<Map<String, dynamic>> _exportIssues = const [];
  bool _svgListHasUpdates = false;

  WorkflowStep get step => _step;

  /// SharePoint List とローカルキャッシュに差分があるとき設定ボタン付近に印を出す。
  bool get svgListHasUpdates => _svgListHasUpdates;

  void setSvgListHasUpdates(bool value) {
    if (_svgListHasUpdates == value) return;
    _svgListHasUpdates = value;
    notifyListeners();
  }

  /// 展開後の編集を、同じ型の全スライドへ書くか。false はこのスライドだけ。
  bool get editAllSlides => _editAllSlides;
  set editAllSlides(bool value) {
    if (_editAllSlides == value) return;
    _editAllSlides = value;
    notifyListeners();
  }

  /// ここまで進んでよい最後のタブ。
  WorkflowStep get reached => _reached;

  String get paper => _paper;
  String get reportPreset => _reportPreset;
  EvaluationCase? get evaluationCase => _evaluationCase;

  bool canOpen(WorkflowStep step) => step.index <= _reached.index;
  String? get projectDirectory => _projectDirectory;

  /// PPTX 出力の初期フォルダ。評価依頼書から作った案件の「評価」。
  String? get evaluationDirectory => _evaluationDirectory;

  /// 表紙を書いた評価レポート。出力はこのファイルへ撮像内容を書く。
  String? get evaluationReportPath => _evaluationReportPath;
  String? get projectPath => _projectPath;
  String? get layoutPath => _layoutPath;
  String? get pptxPath => _pptxPath;
  LayoutResult? get result => _result;
  String? get projectJson => _projectJson;
  bool get busy => _busy;
  bool get canUndo => _canUndo;
  bool get canRedo => _canRedo;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  String? get errorDetail => _errorDetail;
  List<LibrarySource> get librarySources => List.unmodifiable(_librarySources);
  String? get selectedLibraryImageId => _selectedLibraryImageId;
  String? get selectedFrameId => _selectedFrameId;

  /// 画像枠の複数選択。結合用。先頭以外は Ctrl クリックで足す。
  List<String> get selectedFrameIds => List.unmodifiable(_selectedFrameIds);

  /// 同じ枠の、画像本体か見出しのどちらを選んでいるか。
  SelectedPart get selectedPart => _selectedPart;
  String? get selectedSlideId => _selectedSlideId;
  int get slideCount => _slideCount;
  String get titleTemplate => _titleTemplate;
  String get captionTemplate => _captionTemplate;
  String get currentPreset => _currentPreset;

  Map<String, int> get issueCountByPage =>
      Map<String, int>.unmodifiable(_issueCountByPage);
  int get issueTotal => _issueTotal;
  List<Map<String, dynamic>> get exportIssues =>
      List<Map<String, dynamic>>.unmodifiable(_exportIssues);

  void setIssueSummary({
    required Map<String, int> byPage,
    required int total,
    required List<Map<String, dynamic>> issues,
  }) {
    if (mapEquals(_issueCountByPage, byPage) &&
        _issueTotal == total &&
        listEquals(_exportIssues, issues)) {
      return;
    }
    _issueCountByPage
      ..clear()
      ..addAll(byPage);
    _issueTotal = total;
    _exportIssues = List<Map<String, dynamic>>.from(issues);
    notifyListeners();
  }

  /// 展開後にそのスライドだけ変えた並び。未設定なら 1 枚目の型に従う。
  String? slidePreset(String? slideId) {
    if (slideId == null) return null;
    return _slidePresets[slideId];
  }

  bool get hasOpenProject => _projectPath != null && _result != null;

  LibraryImage? libraryImageById(String id) {
    for (final source in _librarySources) {
      for (final group in source.groups) {
        for (final image in group.images) {
          if (image.id == id) return image;
        }
      }
    }
    return null;
  }

  LibraryImage? get selectedLibraryImage {
    final id = _selectedLibraryImageId;
    if (id == null) return null;
    return libraryImageById(id);
  }

  int get totalLibraryImages =>
      _librarySources.fold(0, (sum, source) => sum + source.imageCount);

  List<LibraryImage> get includedLibraryImages => [
    for (final source in _librarySources)
      for (final group in source.groups)
        for (final image in group.images)
          if (image.included) image,
  ];

  void setPaper(String value) {
    if (_paper == value) return;
    _paper = value;
    notifyListeners();
  }

  void setReportPreset(String value) {
    if (_reportPreset == value) return;
    _reportPreset = value;
    notifyListeners();
  }

  void setEvaluationCase(EvaluationCase? value) {
    _evaluationCase = value;
    notifyListeners();
  }

  /// このタブまで開けるようにする。表示中のタブは変えない。
  void reach(WorkflowStep step) {
    if (step.index <= _reached.index) return;
    _reached = step;
    notifyListeners();
  }

  void setStep(WorkflowStep step) {
    if (_step == step) return;
    _step = step;
    notifyListeners();
  }

  /// 今の手順の書き込みをせず、次の手順だけ開けるようにして移動する。
  void skipForward() {
    final next = switch (_step) {
      WorkflowStep.start => WorkflowStep.documents,
      WorkflowStep.documents => WorkflowStep.camera,
      WorkflowStep.camera => WorkflowStep.master,
      WorkflowStep.master => WorkflowStep.expand,
      WorkflowStep.expand => null,
    };
    if (next == null || _busy) return;
    if (next.index > _reached.index) {
      _reached = next;
    }
    _step = next;
    notifyListeners();
  }

  /// 作業中に出した状態表示。完了メッセージへ置き換わっていなければ、作業終了で消す。
  String? _progressStatus;

  void setBusy(bool value, {String? status}) {
    _busy = value;
    if (value && status != null) {
      _statusMessage = status;
      _progressStatus = status;
      _errorMessage = null;
      _errorDetail = null;
    } else if (!value) {
      if (_progressStatus != null && _statusMessage == _progressStatus) {
        _statusMessage = null;
      }
      _progressStatus = null;
    }
    notifyListeners();
  }

  void setError(String? message) {
    if (message == null) {
      _errorMessage = null;
      _errorDetail = null;
    } else {
      final human = humanizeError(message);
      _errorMessage = human.headline;
      _errorDetail = human.detail;
    }
    _busy = false;
    notifyListeners();
  }

  void setStatus(String? message) {
    _statusMessage = message;
    notifyListeners();
  }

  void dismissError() {
    if (_errorMessage == null && _errorDetail == null) return;
    _errorMessage = null;
    _errorDetail = null;
    notifyListeners();
  }

  void dismissStatus() {
    if (_statusMessage == null) return;
    _statusMessage = null;
    notifyListeners();
  }

  /// 言語を切り替えたとき、前の言語のまま残る状態表示を消す。
  void clearMessages() {
    if (_statusMessage == null &&
        _errorMessage == null &&
        _errorDetail == null) {
      return;
    }
    _statusMessage = null;
    _errorMessage = null;
    _errorDetail = null;
    notifyListeners();
  }

  void setProject({
    required String directory,
    required String projectPath,
    required String layoutPath,
    required String pptxPath,
  }) {
    _projectDirectory = directory;
    _projectPath = projectPath;
    _layoutPath = layoutPath;
    _pptxPath = pptxPath;
    _selectedFrameId = null;
    _selectedFrameIds.clear();
    _selectedPart = SelectedPart.frame;
    _selectedSlideId = null;
    notifyListeners();
  }

  void setEvaluationDirectory(String? path) {
    final value = _blankToNull(path);
    if (_evaluationDirectory == value) return;
    _evaluationDirectory = value;
    notifyListeners();
  }

  void setEvaluationReportPath(String? path) {
    final value = _blankToNull(path);
    if (_evaluationReportPath == value) return;
    _evaluationReportPath = value;
    notifyListeners();
  }

  String? _blankToNull(String? path) {
    final next = path?.trim();
    if (next == null || next.isEmpty) return null;
    return next;
  }

  /// 画像ソースだけを記録したとき、他の画面を再描画せず保存内容を合わせる。
  void updateStoredLibraryDocument(String? projectJson) {
    if (projectJson != null) _projectJson = projectJson;
  }

  void updateDocuments({
    LayoutResult? layout,
    String? projectJson,
    Map<String, dynamic>? project,
  }) {
    if (layout != null) _result = layout;
    if (project != null) {
      _projectJson = projectJson ?? jsonEncode(project);
      final templates = _templatesFromMap(project);
      if (templates != null) {
        _titleTemplate = templates.$1;
        _captionTemplate = templates.$2;
      }
      _slideCount = _slideCountFromMap(project);
    } else if (projectJson != null) {
      _projectJson = projectJson;
      final templates = _readTemplates(projectJson);
      if (templates != null) {
        _titleTemplate = templates.$1;
        _captionTemplate = templates.$2;
      }
      _slideCount = _parseSlideCount(projectJson);
    } else {
      _slideCount = _parseSlideCount(_projectJson);
    }
    notifyListeners();
  }

  (String, String)? _templatesFromMap(Map<String, dynamic> decoded) {
    final master = decoded['contentMaster'];
    if (master is! Map) return null;
    final rule = master['assignmentRule'];
    if (rule is! Map) return ('', '');
    final texts = rule['textTemplates'];
    var caption = '';
    if (texts is List) {
      for (final item in texts) {
        if (item is Map && item['template'] is String) {
          caption = item['template'] as String;
          break;
        }
      }
    }
    final title = rule['titleTemplate'];
    return ('${title ?? ''}', caption);
  }

  int _slideCountFromMap(Map<String, dynamic> decoded) {
    final slides = decoded['slides'];
    if (slides is List && slides.isNotEmpty) return slides.length;
    return 1;
  }

  (String, String)? _readTemplates(String json) {
    try {
      final decoded = decodeProjectJson(json);
      if (decoded is! Map) return null;
      return _templatesFromMap(Map<String, dynamic>.from(decoded));
    } on FormatException {
      return null;
    }
  }

  void setHistory({required bool canUndo, required bool canRedo}) {
    if (_canUndo == canUndo && _canRedo == canRedo) return;
    _canUndo = canUndo;
    _canRedo = canRedo;
    notifyListeners();
  }

  void closeProject() {
    _libraryTrackingSuspended = true;
    _pendingSlideEdit = null;
    _pendingTemplateEdit = null;
    _reached = WorkflowStep.start;
    _evaluationCase = null;
    _evaluationDirectory = null;
    _evaluationReportPath = null;
    _librarySources.clear();
    _observedLibrary = const [];
    _selectedLibraryImageId = null;
    librarySelection.clear();
    _slidePresets.clear();
    _titleTemplate = '';
    _captionTemplate = '';
    _currentPreset = 'horizontal-2';
    _statusMessage = null;
    _errorMessage = null;
    _errorDetail = null;
    _projectDirectory = null;
    _projectPath = null;
    _layoutPath = null;
    _pptxPath = null;
    _result = null;
    _projectJson = null;
    _step = WorkflowStep.start;
    _selectedFrameId = null;
    _selectedFrameIds.clear();
    _selectedPart = SelectedPart.frame;
    _selectedSlideId = null;
    _slideCount = 1;
    _canUndo = false;
    _canRedo = false;
    _issueCountByPage.clear();
    _issueTotal = 0;
    _exportIssues = const [];
    notifyListeners();
    _libraryTrackingSuspended = false;
  }

  void addLibrarySource(LibrarySource source) {
    _librarySources.removeWhere((item) => item.id == source.id);
    _librarySources.add(source);
    notifyListeners();
  }

  /// コメント分類へ画像を足す。同じパスは足さない。追加した枚数を返す。
  int appendLibraryImages({
    required String sourceId,
    required String groupId,
    required List<String> paths,
  }) {
    final index = _librarySources.indexWhere((source) => source.id == sourceId);
    if (index < 0 || paths.isEmpty) return 0;
    final source = _librarySources[index];
    final group = source.groups.where((item) => item.id == groupId);
    if (group.isEmpty) return 0;
    final images = imagesForGroup(
      sourceId: sourceId,
      group: group.first,
      paths: paths,
      existingPaths: libraryPathsIn(source),
    );
    if (images.isEmpty) return 0;
    _librarySources[index] = LibrarySource(
      id: source.id,
      kind: source.kind,
      label: source.label,
      origin: source.origin,
      zipCatalog: source.zipCatalog,
      zipPath: source.zipPath,
      truncated: source.truncated,
      groups: [
        for (final item in source.groups)
          if (item.id != groupId)
            item
          else
            LibraryGroup(
              id: item.id,
              label: item.label,
              images: [...item.images, ...images],
            ),
      ],
    );
    notifyListeners();
    return images.length;
  }

  /// 分類を足す。同じ名前があるときや空のときは、その理由を返す。
  String? addLibraryGroup({required String sourceId, required String name}) {
    final label = name.trim();
    if (label.isEmpty) return AppLocale.current.errGroupNameRequired;
    final index = _librarySources.indexWhere((item) => item.id == sourceId);
    if (index < 0) return AppLocale.current.errLibraryMissing;
    final source = _librarySources[index];
    if (source.groups.any((group) => _sameClassification(group, label))) {
      return AppLocale.current.errDuplicateGroup;
    }
    final group = LibraryGroup(
      id: _freshGroupId(source, label),
      label: label,
      images: const [],
    );
    final groups = [...source.groups];
    final otherAt = groups.indexWhere(isCatchAllGroup);
    if (otherAt < 0) {
      groups.add(group);
    } else {
      groups.insert(otherAt, group);
    }
    _librarySources[index] = _copySource(source, groups);
    notifyListeners();
    return null;
  }

  /// 分類を外す。中の画像は「その他」へ移し、移した枚数を返す。その他自体は外せない。
  int removeLibraryGroup({required String sourceId, required String groupId}) {
    final index = _librarySources.indexWhere((item) => item.id == sourceId);
    if (index < 0) return -1;
    final source = _librarySources[index];
    final targets = source.groups.where((group) => group.id == groupId);
    if (targets.isEmpty || isCatchAllGroup(targets.first)) return -1;
    final removed = targets.first;
    final displaced = [
      for (final image in removed.images) image.copyWith(clearComment: true),
    ];
    final groups = [
      for (final group in source.groups)
        if (group.id != groupId) group,
    ];
    if (displaced.isNotEmpty) {
      final otherAt = groups.indexWhere(isCatchAllGroup);
      if (otherAt < 0) {
        groups.add(
          LibraryGroup(
            id: _freshGroupId(source, 'その他'),
            label: _catchAllLabel(source),
            images: _numbered(displaced),
          ),
        );
      } else {
        final other = groups[otherAt];
        groups[otherAt] = LibraryGroup(
          id: other.id,
          label: other.label,
          images: _numbered([...other.images, ...displaced]),
        );
      }
    }
    if (groups.isEmpty) {
      _librarySources.removeAt(index);
    } else {
      _librarySources[index] = _copySource(source, groups);
    }
    notifyListeners();
    return displaced.length;
  }

  /// ファイル名ごとの分類結果で、同じソースの画像を振り直す。移した枚数を返す。
  int reclassifyLibrary({
    required String sourceId,
    required Map<String, String> categoryByName,
  }) {
    final index = _librarySources.indexWhere((item) => item.id == sourceId);
    if (index < 0 || categoryByName.isEmpty) return 0;
    final source = _librarySources[index];
    final wanted = <String, String>{};
    for (final entry in categoryByName.entries) {
      final name = entry.key.trim().toLowerCase();
      final category = entry.value.trim();
      if (name.isEmpty || category.isEmpty) continue;
      wanted[name] = category;
    }
    if (wanted.isEmpty) return 0;
    final shells = <LibraryGroup>[
      for (final group in source.groups)
        LibraryGroup(id: group.id, label: group.label, images: const []),
    ];
    final staying = <String, List<LibraryImage>>{
      for (final group in shells) group.id: <LibraryImage>[],
    };
    final incoming = <String, List<LibraryImage>>{};
    var moved = 0;
    for (final group in source.groups) {
      for (final image in group.images) {
        final category = wanted[image.name.trim().toLowerCase()];
        final target = category == null
            ? group
            : _ensureClassification(source, shells, incoming, category);
        final comment = isCatchAllGroup(target)
            ? null
            : (commentToken(target) ?? target.label);
        final next = image.copyWith(
          listComment: comment,
          clearComment: comment == null,
        );
        if (target.id == group.id) {
          staying.putIfAbsent(target.id, () => []).add(next);
        } else {
          moved += 1;
          incoming.putIfAbsent(target.id, () => []).add(next);
        }
      }
    }
    if (moved == 0) return 0;
    _librarySources[index] = _copySource(source, [
      for (final group in shells)
        LibraryGroup(
          id: group.id,
          label: group.label,
          images: _numbered([
            ...staying[group.id] ?? const [],
            ...incoming[group.id] ?? const [],
          ]),
        ),
    ]);
    notifyListeners();
    return moved;
  }

  LibraryGroup _ensureClassification(
    LibrarySource source,
    List<LibraryGroup> shells,
    Map<String, List<LibraryImage>> incoming,
    String category,
  ) {
    final catchAll = category == 'その他';
    if (catchAll) {
      for (final group in shells) {
        if (isCatchAllGroup(group)) return group;
      }
    } else {
      for (final group in shells) {
        if (_sameClassification(group, category)) return group;
      }
    }
    final label = catchAll ? _catchAllLabel(source) : category;
    final created = LibraryGroup(
      id: _freshGroupId(
        LibrarySource(
          id: source.id,
          kind: source.kind,
          label: source.label,
          origin: source.origin,
          groups: shells,
        ),
        catchAll ? 'その他' : category,
      ),
      label: label,
      images: const [],
    );
    if (catchAll) {
      shells.add(created);
    } else {
      final otherAt = shells.indexWhere(isCatchAllGroup);
      if (otherAt < 0) {
        shells.add(created);
      } else {
        shells.insert(otherAt, created);
      }
    }
    incoming[created.id] = <LibraryImage>[];
    return created;
  }

  bool _sameClassification(LibraryGroup group, String label) {
    if (isCatchAllGroup(group) && label == 'その他') return true;
    final token = commentToken(group);
    final existing = (token ?? group.label).trim().toLowerCase();
    return existing == label.toLowerCase();
  }

  String _freshGroupId(LibrarySource source, String label) {
    final slug = label.toLowerCase().replaceAll(RegExp(r'\s+'), '-');
    final base = label == 'その他' ? '${source.id}:other' : '${source.id}:$slug';
    if (!source.groups.any((group) => group.id == base)) return base;
    var number = 2;
    while (source.groups.any((group) => group.id == '$base:$number')) {
      number += 1;
    }
    return '$base:$number';
  }

  String _catchAllLabel(LibrarySource source) {
    for (final group in source.groups) {
      final at = group.label.lastIndexOf(' / ');
      if (at > 0) return '${group.label.substring(0, at)} / その他';
    }
    return 'その他';
  }

  LibrarySource _copySource(LibrarySource source, List<LibraryGroup> groups) {
    return LibrarySource(
      id: source.id,
      kind: source.kind,
      label: source.label,
      origin: source.origin,
      zipCatalog: source.zipCatalog,
      zipPath: source.zipPath,
      truncated: source.truncated,
      groups: groups,
    );
  }

  /// 同じソースの別の分類へ画像を移す。移した画像は先の分類の末尾になり、番号は並び直す。
  void moveLibraryImage({
    required String imageId,
    required String sourceId,
    required String groupId,
  }) {
    final index = _librarySources.indexWhere((item) => item.id == sourceId);
    if (index < 0) return;
    final source = _librarySources[index];
    LibraryGroup? origin;
    LibraryImage? image;
    for (final group in source.groups) {
      for (final item in group.images) {
        if (item.id == imageId) {
          origin = group;
          image = item;
        }
      }
    }
    if (image == null || origin == null || origin.id == groupId) return;
    final targets = source.groups.where((group) => group.id == groupId);
    if (targets.isEmpty) return;
    final comment = _commentForGroup(targets.first);
    final moved = image.copyWith(
      listComment: comment,
      clearComment: comment == null,
    );
    _librarySources[index] = LibrarySource(
      id: source.id,
      kind: source.kind,
      label: source.label,
      origin: source.origin,
      zipCatalog: source.zipCatalog,
      zipPath: source.zipPath,
      truncated: source.truncated,
      groups: [
        for (final group in source.groups)
          LibraryGroup(
            id: group.id,
            label: group.label,
            images: _numbered(
              group.id == groupId
                  ? [...group.images, moved]
                  : [
                      for (final item in group.images)
                        if (item.id != imageId) item,
                    ],
            ),
          ),
      ],
    );
    notifyListeners();
  }

  /// 選んだ画像を、それぞれのソース内の指定分類へまとめて移す。
  /// [newGroup] のときは、分類の作成と移動を1回の操作として行う。
  String? moveLibraryImages({
    required Set<String> imageIds,
    String? sourceId,
    String? groupId,
    String? newGroup,
    String? categoryName,
  }) {
    if (imageIds.isEmpty) return null;
    final creating = newGroup != null;
    final name = (newGroup ?? categoryName ?? '').trim();
    if (creating && name.isEmpty) return AppLocale.current.errGroupNameRequired;

    final affected = <int>[];
    for (var i = 0; i < _librarySources.length; i++) {
      final source = _librarySources[i];
      if (source.groups.any(
        (group) => group.images.any((image) => imageIds.contains(image.id)),
      )) {
        affected.add(i);
      }
    }
    if (affected.isEmpty) return null;

    final replacements = <int, LibrarySource>{};
    for (final index in affected) {
      final source = _librarySources[index];
      LibraryGroup? target;
      if (!creating) {
        if (source.id == sourceId && groupId != null) {
          for (final group in source.groups) {
            if (group.id == groupId) target = group;
          }
        } else if (categoryName != null) {
          for (final group in source.groups) {
            if (_sameClassification(group, categoryName)) {
              target = group;
              break;
            }
          }
        }
        if (target == null && categoryName == null) {
          return AppLocale.current.errLibraryMissing;
        }
      } else {
        for (final group in source.groups) {
          if (_sameClassification(group, name)) {
            return AppLocale.current.errDuplicateGroup;
          }
        }
      }

      var groups = [...source.groups];
      if (target == null) {
        final label = name;
        target = LibraryGroup(
          id: _freshGroupId(source, label),
          label: label == 'その他' ? _catchAllLabel(source) : label,
          images: const [],
        );
        final otherAt = groups.indexWhere(isCatchAllGroup);
        if (otherAt < 0 || isCatchAllGroup(target)) {
          groups.add(target);
        } else {
          groups.insert(otherAt, target);
        }
      }
      final destination = target;
      final comment = _commentForGroup(destination);
      final moved = <LibraryImage>[];
      final changed = <String>{destination.id};
      for (final group in source.groups) {
        if (group.id == destination.id) continue;
        for (final image in group.images) {
          if (imageIds.contains(image.id)) {
            moved.add(
              image.copyWith(
                listComment: comment,
                clearComment: comment == null,
              ),
            );
            changed.add(group.id);
          }
        }
      }
      if (moved.isEmpty) continue;
      groups = [
        for (final group in groups)
          if (!changed.contains(group.id))
            group
          else
            LibraryGroup(
              id: group.id,
              label: group.label,
              images: _numbered(
                group.id == destination.id
                    ? [...group.images, ...moved]
                    : [
                        for (final image in group.images)
                          if (!imageIds.contains(image.id)) image,
                      ],
              ),
            ),
      ];
      replacements[index] = _copySource(source, groups);
    }
    if (replacements.isEmpty) return null;
    replacements.forEach((index, source) => _librarySources[index] = source);
    notifyListeners();
    return null;
  }

  /// 複数画像を一覧から外した後の状態を作る。元の画像ファイルには触れない。
  List<LibrarySource> libraryWithoutImages(Set<String> imageIds) {
    final result = <LibrarySource>[];
    for (final source in _librarySources) {
      final contains = source.groups.any(
        (group) => group.images.any((image) => imageIds.contains(image.id)),
      );
      if (!contains) {
        result.add(source);
        continue;
      }
      final keepEmpty = sourceGroupsByComment(source);
      final groups = <LibraryGroup>[];
      for (final group in source.groups) {
        final images = [
          for (final image in group.images)
            if (!imageIds.contains(image.id)) image,
        ];
        if (images.isEmpty && !keepEmpty) continue;
        groups.add(
          images.length == group.images.length
              ? group
              : LibraryGroup(id: group.id, label: group.label, images: images),
        );
      }
      if (groups.isNotEmpty) result.add(_copySource(source, groups));
    }
    return result;
  }

  void replaceLibrarySources(List<LibrarySource> sources) {
    _librarySources
      ..clear()
      ..addAll(sources);
    _pruneLibrarySelection();
    notifyListeners();
  }

  void _pruneLibrarySelection() {
    final ids = <String>{
      for (final source in _librarySources)
        for (final group in source.groups)
          for (final image in group.images) image.id,
    };
    if (_selectedLibraryImageId != null &&
        !ids.contains(_selectedLibraryImageId)) {
      _selectedLibraryImageId = null;
    }
    if (librarySelection.ids.any((id) => !ids.contains(id))) {
      librarySelection.set(
        librarySelection.ids.where(ids.contains),
        anchor: librarySelection.anchor,
      );
    }
  }

  String? _commentForGroup(LibraryGroup group) {
    final token = commentToken(group);
    if (token != null) return token;
    final label = group.label.trim();
    if (label.isEmpty || label == 'その他') return null;
    return label;
  }

  List<LibraryImage> _numbered(List<LibraryImage> images) {
    return [
      for (var index = 0; index < images.length; index++)
        images[index].copyWith(listIndex: index + 1),
    ];
  }

  /// 一覧から画像を 1 枚外す。コメント分類は空でも残し、それ以外は空になったソースを外す。
  void removeLibraryImage(String imageId) {
    for (var index = 0; index < _librarySources.length; index++) {
      final source = _librarySources[index];
      final keepEmpty = sourceGroupsByComment(source);
      final nextGroups = <LibraryGroup>[];
      var removed = false;
      for (final group in source.groups) {
        final images = [
          for (final image in group.images)
            if (image.id != imageId) image,
        ];
        if (images.length != group.images.length) removed = true;
        if (images.isEmpty && !keepEmpty) continue;
        nextGroups.add(
          LibraryGroup(id: group.id, label: group.label, images: images),
        );
      }
      if (!removed) continue;
      if (nextGroups.isEmpty) {
        _librarySources.removeAt(index);
      } else {
        _librarySources[index] = LibrarySource(
          id: source.id,
          kind: source.kind,
          label: source.label,
          origin: source.origin,
          zipCatalog: source.zipCatalog,
          zipPath: source.zipPath,
          truncated: source.truncated,
          groups: nextGroups,
        );
      }
      if (_selectedLibraryImageId == imageId) {
        _selectedLibraryImageId = null;
      }
      _pruneLibrarySelection();
      notifyListeners();
      return;
    }
  }

  void removeLibrarySource(String id) {
    _librarySources.removeWhere((source) => source.id == id);
    _pruneLibrarySelection();
    notifyListeners();
  }

  void clearLibrary() {
    _librarySources.clear();
    _selectedLibraryImageId = null;
    librarySelection.clear();
    notifyListeners();
  }

  void setLibraryImageIncluded(String imageId, bool included) {
    setLibraryImageIdsIncluded({imageId}, included: included);
  }

  /// 指定した画像の使用有無をまとめて変える。
  ///
  /// [onlyThese] のときは一致した画像だけを使い、それ以外は外す。
  void setLibraryImageIdsIncluded(
    Set<String> imageIds, {
    required bool included,
    bool onlyThese = false,
  }) {
    if (imageIds.isEmpty && !onlyThese) return;
    var changed = false;
    for (var index = 0; index < _librarySources.length; index++) {
      final source = _librarySources[index];
      List<LibraryGroup>? groups;
      for (var g = 0; g < source.groups.length; g++) {
        final group = source.groups[g];
        List<LibraryImage>? images;
        for (var i = 0; i < group.images.length; i++) {
          final image = group.images[i];
          final hit = imageIds.contains(image.id);
          final next = onlyThese ? hit : (hit ? included : image.included);
          if (next == image.included) continue;
          images ??= List<LibraryImage>.of(group.images);
          images[i] = image.copyWith(included: next);
        }
        if (images != null) {
          groups ??= List<LibraryGroup>.of(source.groups);
          groups[g] = LibraryGroup(
            id: group.id,
            label: group.label,
            images: images,
          );
        }
      }
      if (groups == null) continue;
      changed = true;
      _librarySources[index] = LibrarySource(
        id: source.id,
        kind: source.kind,
        label: source.label,
        origin: source.origin,
        zipCatalog: source.zipCatalog,
        zipPath: source.zipPath,
        truncated: source.truncated,
        groups: groups,
      );
    }
    if (changed) notifyListeners();
  }

  void selectLibraryImage(String? id) {
    final same =
        _selectedLibraryImageId == id &&
        (id == null
            ? librarySelection.length == 0
            : librarySelection.length == 1 && librarySelection.contains(id));
    librarySelection.set(id == null ? const <String>[] : [id], anchor: id);
    if (_selectedLibraryImageId == id) {
      if (!same) notifyListeners();
      return;
    }
    _selectedLibraryImageId = id;
    notifyListeners();
  }

  /// 表示中の順序に従って、単一・追加・範囲選択を行う。
  void clickLibraryImage(
    String id,
    List<String> visibleOrder, {
    bool control = false,
    bool shift = false,
  }) {
    if (!control && !shift) {
      selectLibraryImage(id);
      return;
    }
    final next = <String>{...librarySelection.ids};
    var anchor = librarySelection.anchor;
    if (shift) {
      final end = visibleOrder.indexOf(id);
      final start = anchor == null ? -1 : visibleOrder.indexOf(anchor);
      if (!control) next.clear();
      if (end >= 0 && start >= 0) {
        final from = start < end ? start : end;
        final to = start < end ? end : start;
        next.addAll(visibleOrder.getRange(from, to + 1));
      } else if (end >= 0) {
        next.add(id);
        anchor = id;
      }
    } else {
      if (!next.remove(id)) next.add(id);
      anchor = id;
    }
    setLibrarySelection(next, anchor: anchor, primary: id);
  }

  void setLibrarySelection(
    Iterable<String> ids, {
    String? anchor,
    String? primary,
  }) {
    final next = Set<String>.of(ids);
    final previousCount = librarySelection.length;
    final previousPrimary = _selectedLibraryImageId;
    librarySelection.set(next, anchor: anchor);
    if (primary != null && next.contains(primary)) {
      _selectedLibraryImageId = primary;
    } else if (_selectedLibraryImageId == null ||
        !next.contains(_selectedLibraryImageId)) {
      _selectedLibraryImageId = next.isEmpty ? null : next.last;
    }
    // 複数選択の変更は画像ソース内だけで描画する。
    // 1枚を枠へ配置するボタンの状態が変わる場合だけ全体へ知らせる。
    final placementChanged =
        (previousCount == 1) != (next.length == 1) ||
        (next.length == 1 && previousPrimary != _selectedLibraryImageId);
    if (placementChanged) notifyListeners();
  }

  void selectFrame(
    String? id, {
    SelectedPart part = SelectedPart.frame,
    bool additive = false,
  }) {
    if (id == null) {
      _selectedFrameId = null;
      _selectedFrameIds.clear();
      _selectedPart = SelectedPart.frame;
      notifyListeners();
      return;
    }
    if (additive && part == SelectedPart.frame) {
      if (_selectedFrameIds.contains(id)) {
        _selectedFrameIds.remove(id);
        if (_selectedFrameIds.isEmpty) {
          _selectedFrameId = null;
          _selectedPart = SelectedPart.frame;
        } else {
          _selectedFrameId = _selectedFrameIds.last;
          _selectedPart = SelectedPart.frame;
        }
      } else {
        if (_selectedFrameId != null &&
            !_selectedFrameIds.contains(_selectedFrameId)) {
          _selectedFrameIds.add(_selectedFrameId!);
        }
        _selectedFrameIds.add(id);
        _selectedFrameId = id;
        _selectedPart = SelectedPart.frame;
      }
      notifyListeners();
      return;
    }
    _selectedFrameId = id;
    _selectedFrameIds
      ..clear()
      ..add(id);
    _selectedPart = part;
    notifyListeners();
  }

  void selectSlide(String? id) {
    _selectedSlideId = id;
    notifyListeners();
  }

  void setTemplates({String? title, String? caption}) {
    if (title != null) _titleTemplate = title;
    if (caption != null) _captionTemplate = caption;
    notifyListeners();
  }

  void setPreset(String preset) {
    _currentPreset = preset;
    notifyListeners();
  }

  void setSlidePreset(String slideId, String preset) {
    _slidePresets[slideId] = preset;
    notifyListeners();
  }

  void clearSlidePresets() {
    if (_slidePresets.isEmpty) return;
    _slidePresets.clear();
    notifyListeners();
  }

  int _parseSlideCount(String? json) {
    if (json == null) return 1;
    try {
      final decoded = decodeProjectJson(json);
      if (decoded is Map && decoded['slides'] is List) {
        final count = (decoded['slides'] as List).length;
        if (count > 0) return count;
      }
    } on FormatException {
      return 1;
    }
    return 1;
  }
}
