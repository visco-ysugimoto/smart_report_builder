import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/session_ipc.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

AppLocalizations get _l => AppLocale.current;

/// 配置 JSON がディスクに書かれたとき。PPTX の書き出し完了は待たない。
void Function(String layoutPath)? reportLayoutReady;

/// 開いているプロジェクトの編集を、保存までメモリに留める。
final reportSession = ReportSession();

const _sessionDirectCommands = {
  'new-project',
  'open-pptx',
  'export-pptx',
  'fill-cover',
  'fill-equipment',
  'layout-spec',
  'layout-preview',
  'fill-layout',
  'sync-svg-list',
};

class _SessionWaiter {
  _SessionWaiter({
    required this.requestId,
    required this.generation,
    required this.completer,
  });

  final int requestId;
  final int generation;
  final Completer<Map<String, dynamic>> completer;
}

class ReportSession {
  Process? _process;
  Future<void> _queue = Future<void>.value();
  _SessionWaiter? _waiter;
  final SessionReplyGate _ipc = SessionReplyGate();
  String? _layoutPath;
  Map<String, dynamic>? projectDocument;
  Map<String, dynamic>? layoutDocument;
  String? _projectJson;
  String? _layoutJson;
  bool dirty = false;
  bool canUndo = false;
  bool canRedo = false;
  bool _opened = false;
  bool imageLibraryChanged = false;
  Map<String, dynamic>? restoredImageLibrary;

  String? get openedLayoutPath => _layoutPath;

  /// 互換用。文書 Map があるときだけ encode する（遅延）。
  String? get projectJson {
    final cached = _projectJson;
    if (cached != null) return cached;
    final document = projectDocument;
    if (document == null) return null;
    return _projectJson = jsonEncode(document);
  }

  set projectJson(String? value) {
    _projectJson = value;
    if (value == null) {
      projectDocument = null;
      return;
    }
    try {
      final decoded = jsonDecode(value);
      projectDocument = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : null;
    } on FormatException {
      projectDocument = null;
    }
  }

  /// projectDocument を直接書き換えたあとに encode キャッシュだけ捨てる。
  void invalidateProjectJsonCache() {
    _projectJson = null;
  }

  String? get layoutJson {
    final cached = _layoutJson;
    if (cached != null) return cached;
    final document = layoutDocument;
    if (document == null) return null;
    return _layoutJson = jsonEncode(document);
  }

  set layoutJson(String? value) {
    _layoutJson = value;
    if (value == null) {
      layoutDocument = null;
      return;
    }
    try {
      final decoded = jsonDecode(value);
      layoutDocument = decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : null;
    } on FormatException {
      layoutDocument = null;
    }
  }

  bool covers(String layoutPath) {
    final opened = _layoutPath;
    if (!_opened ||
        opened == null ||
        layoutDocument == null ||
        projectDocument == null) {
      return false;
    }
    return _samePath(opened, layoutPath);
  }

  void forgetSnapshot() {
    _layoutPath = null;
    layoutDocument = null;
    projectDocument = null;
    _layoutJson = null;
    _projectJson = null;
    dirty = false;
    canUndo = false;
    canRedo = false;
  }

  Future<void> open({
    required String pythonExecutable,
    required String projectPath,
    required String layoutPath,
    required String pptxPath,
  }) {
    return _enqueue(() async {
      await _ensure(pythonExecutable);
      final reply = await _request({
        'op': 'open',
        'project': projectPath,
        'layout': layoutPath,
        'pptx': pptxPath,
      });
      _opened = reply['code'] == 0;
      if (!_opened) {
        throw FormatException(_replyError(reply, _l.errCannotOpenProject));
      }
      _layoutPath = layoutPath;
      _takeDocuments(reply);
    });
  }

  Future<void> save({String? export, String? base}) {
    return _enqueue(() async {
      await _requireProcess();
      final reply = await _request({'op': 'save', if (export != null) 'export': export, if (base != null) 'base': base});
      if (reply['code'] != 0) {
        throw FormatException(_replyError(reply, _l.errSaveFailed));
      }
      _takeDocuments(reply);
      dirty = false;
    });
  }

  void close() {
    final process = _process;
    _process = null;
    _opened = false;
    forgetSnapshot();
    process?.kill();
  }

  Future<ProcessResult> run(String executable, List<String> arguments) {
    return _enqueue(() async {
      final args = _roiEditArgs(arguments);
      final command = args.isEmpty ? null : args.first;
      await _ensure(executable);
      if (!_opened &&
          (command == null || !_sessionDirectCommands.contains(command))) {
        throw FormatException(_l.errProjectNotReady);
      }
      final reply = await _request({'op': 'run', 'args': args});
      _takeDocuments(reply);
      if (command == 'undo' || command == 'redo') {
        imageLibraryChanged =
            reply['code'] == 0 && reply['imageLibraryChanged'] == true;
        final library = reply['imageLibrary'];
        restoredImageLibrary = library is Map
            ? Map<String, dynamic>.from(library)
            : null;
      }
      return ProcessResult(
        _process?.pid ?? 0,
        reply['code'] is int ? reply['code'] as int : 1,
        reply['stdout']?.toString() ?? '',
        reply['stderr']?.toString() ?? '',
      );
    });
  }

  Future<void> updateLibrary({
    required String projectPath,
    required Map<String, Object?> library,
    Map<String, Object?>? before,
    List<List<String>> unbind = const [],
    bool metadataOnly = false,
  }) {
    return _enqueue(() async {
      await _requireProcess();
      final reply = await _request({
        'op': 'library',
        'project': projectPath,
        'library': library,
        if (metadataOnly) 'metadataOnly': true,
        if (before != null) 'before': before,
        if (unbind.isNotEmpty) 'unbind': unbind,
      });
      _takeDocuments(reply);
      if (reply['code'] != 0) {
        throw FormatException(_replyError(reply, _l.errSaveFailed));
      }
      if (reply.containsKey('imageLibrary') && projectDocument != null) {
        projectDocument!['imageLibrary'] = reply['imageLibrary'];
        _projectJson = null;
      }
    });
  }

  Future<Map<String, dynamic>> textFormat(Map<String, Object?> request) {
    return _enqueue(() async {
      await _requireProcess();
      final reply = await _request({...request, 'op': 'text-format'});
      _takeDocuments(reply);
      if (reply['code'] != 0) {
        throw FormatException(_replyError(reply, '書式を変更できませんでした'));
      }
      return Map<String, dynamic>.from(
        jsonDecode(reply['stdout'] as String) as Map,
      );
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _ensure(String python) async {
    if (_process != null) {
      return;
    }
    final process = await Process.start(
      python,
      ['-m', 'smart_report_builder.roi_edit', 'session'],
      environment: const {'PYTHONIOENCODING': 'utf-8', 'PYTHONUTF8': '1'},
    );
    _process = process;
    _opened = false;
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (!identical(_process, process)) return;
          final waiter = _waiter;
          if (waiter == null || waiter.completer.isCompleted || line.isEmpty) {
            return;
          }
          // 大量画像の応答を ID 確認と本文取得で二度デコードしない。
          Object? decoded;
          try {
            decoded = jsonDecode(line);
          } on FormatException {
            return;
          }
          if (decoded is! Map) return;
          final id = decoded['id'];
          final int? replyId = id is int ? id : (id is num ? id.toInt() : null);
          if (!_ipc.shouldAcceptReply(
            replyId: replyId,
            expectedRequestId: waiter.requestId,
            waiterGeneration: waiter.generation,
          )) {
            return;
          }
          waiter.completer.complete(Map<String, dynamic>.from(decoded));
        });
    process.stderr.drain<void>();
    process.exitCode.then((_) {
      if (identical(_process, process)) {
        _process = null;
        _opened = false;
        _ipc.invalidateGeneration();
        final waiter = _waiter;
        if (waiter != null && !waiter.completer.isCompleted) {
          waiter.completer.completeError(FormatException(_l.errEditorNotRunning));
        }
      }
    });
  }

  Future<void> _requireProcess() async {
    if (_process == null || !_opened) {
      throw FormatException(_l.errProjectNotReady);
    }
  }

  Future<Map<String, dynamic>> _request(Map<String, dynamic> body) async {
    final process = _process;
    if (process == null) {
      throw FormatException(_l.errEditorNotRunning);
    }
    final requestId = _ipc.allocateRequestId();
    final waiter = Completer<Map<String, dynamic>>();
    final pending = _SessionWaiter(
      requestId: requestId,
      generation: _ipc.generation,
      completer: waiter,
    );
    _waiter = pending;
    final response = waiter.future.timeout(
      const Duration(minutes: 3),
      onTimeout: () {
        _ipc.invalidateGeneration();
        if (identical(_process, process)) {
          _process = null;
          _opened = false;
          process.kill();
        }
        throw FormatException(_l.errEditorTimeout);
      },
    );
    process.stdin.writeln(jsonEncode({...body, 'id': requestId}));
    try {
      final results = await Future.wait<Object?>([response, process.stdin.flush()], eagerError: true);
      return results.first as Map<String, dynamic>;
    } finally {
      _waiter = null;
    }
  }

  void _takeDocuments(Map<String, dynamic> reply) {
    // project/layout が null のときは省略（activate-slide / layout-preview）。既存を保つ。
    final project = reply['project'];
    if (project is Map) {
      projectDocument = Map<String, dynamic>.from(project);
      _projectJson = null;
    }
    final layout = reply['layout'];
    if (layout is Map) {
      layoutDocument = Map<String, dynamic>.from(layout);
      _layoutJson = null;
    }
    if (reply.containsKey('dirty')) {
      dirty = reply['dirty'] == true;
    }
    if (reply.containsKey('canUndo')) {
      canUndo = reply['canUndo'] == true;
    }
    if (reply.containsKey('canRedo')) {
      canRedo = reply['canRedo'] == true;
    }
  }
}

String _replyError(Map<String, dynamic> reply, String fallback) {
  final message = reply['stderr']?.toString().trim() ?? '';
  return message.isEmpty ? fallback : message;
}

List<String> _roiEditArgs(List<String> arguments) {
  final args = [...arguments];
  if (args.isNotEmpty && args.first == '-m') {
    args.removeAt(0);
  }
  if (args.isNotEmpty && args.first == 'smart_report_builder.roi_edit') {
    args.removeAt(0);
  }
  return args;
}

bool _samePath(String left, String right) {
  return left.replaceAll('\\', '/').toLowerCase() ==
      right.replaceAll('\\', '/').toLowerCase();
}

Future<ProcessResult> runReportCommand(
  String executable,
  List<String> arguments,
) {
  return reportSession.run(executable, arguments);
}

/// 新しい ROI を追加する。戻り値は拡大枠 ID、`-`、`ambiguous` のいずれか。
Future<String> createNormalizedRoi({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String sourceElementId,
  required SlideRect normalized,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'create',
    projectPath,
    sourceElementId,
    _number(normalized.x),
    _number(normalized.y),
    _number(normalized.width),
    _number(normalized.height),
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRoiAdd : message);
  }
  return _zoomLabel('${result.stdout}');
}

String _zoomLabel(String stdout) {
  for (final line in stdout.split('\n')) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('zoom ')) {
      continue;
    }
    final value = trimmed.substring('zoom '.length).trim();
    return value.isEmpty ? '-' : value;
  }
  return '-';
}

class ZoomUpdate {
  const ZoomUpdate({required this.zoomLabel, required this.replacedRoiId});

  final String zoomLabel;
  final String? replacedRoiId;
}

/// 選択した ROI の拡大枠への連動を付け替える。
Future<ZoomUpdate> setRoiZoom({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
  required bool linked,
  String? zoomElementId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    linked ? 'link' : 'unlink',
    projectPath,
    roiId,
    if (linked && zoomElementId != null) ...['--zoom', zoomElementId],
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRoiLink : message);
  }
  return _zoomUpdate('${result.stdout}');
}

ZoomUpdate _zoomUpdate(String stdout) {
  var zoomLabel = '-';
  String? replaced;
  for (final line in stdout.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('zoom ')) {
      final value = trimmed.substring('zoom '.length).trim();
      zoomLabel = value.isEmpty ? '-' : value;
    } else if (trimmed.startsWith('replaced ')) {
      final value = trimmed.substring('replaced '.length).trim();
      replaced = value.isEmpty || value == '-' ? null : value;
    }
  }
  return ZoomUpdate(zoomLabel: zoomLabel, replacedRoiId: replaced);
}

class DuplicateResult {
  const DuplicateResult({required this.roiId, required this.shifted});

  final String roiId;
  final bool shifted;
}

/// `duplicate` コマンドの標準出力から、新しい ID と移動の有無を読む。
DuplicateResult parseDuplicateResult(String stdout) {
  String? roiId;
  var shifted = true;
  for (final line in stdout.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('duplicated ')) {
      roiId = trimmed.substring('duplicated '.length).trim();
    } else if (trimmed == 'shift no') {
      shifted = false;
    } else if (trimmed == 'shift yes') {
      shifted = true;
    }
  }
  if (roiId == null || roiId.isEmpty) {
    throw FormatException(_l.errRoiCopyId);
  }
  return DuplicateResult(roiId: roiId, shifted: shifted);
}

/// 選択した ROI を複製し、配置と PPTX を計算し直す。
Future<DuplicateResult> duplicateRoi({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'duplicate',
    projectPath,
    roiId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRoiCopy : message);
  }
  return parseDuplicateResult('${result.stdout}');
}

/// 選択した ROI の表示名だけを変え、配置と PPTX を計算し直す。
Future<void> renameRoi({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
  required String name,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'rename',
    projectPath,
    roiId,
    '--name',
    name.trim(),
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRoiName : message);
  }
}

/// 直前の ROI 操作を一つ戻し、配置と PPTX を計算し直す。
Future<void> undoLastRoiEdit({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'undo',
    projectPath,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRoiUndo : message);
  }
}

/// 元に戻した直前の ROI 操作をやり直し、配置と PPTX を計算し直す。
Future<void> redoLastRoiEdit({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'redo',
    projectPath,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRoiRedo : message);
  }
}

/// ファイル選択は同時に 1 つだけ開く。連打でダイアログが積み重ならないようにする。
bool _fileDialogBusy = false;

Future<T> _oneFileDialog<T>(Future<T> Function() open, T ifBusy) async {
  if (_fileDialogBusy) return ifBusy;
  _fileDialogBusy = true;
  try {
    return await open();
  } finally {
    _fileDialogBusy = false;
  }
}

/// 画像ファイルを選ぶ。キャンセルしたときは null。元ファイルは開かない。
Future<String?> pickImageFile() {
  return _oneFileDialog(() async {
    final script =
        r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Filter = '__FILTER__'
$dialog.CheckFileExists = $true
$result = $dialog.ShowDialog()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.WriteLine($dialog.FileName)
}
'''
            .replaceAll('__FILTER__', _l.imageFileFilter);
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-STA',
      '-Command',
      script,
    ]);
    if (result.exitCode != 0) {
      final message = '${result.stderr}'.trim();
      throw FormatException(message.isEmpty ? _l.errPickImage : message);
    }
    final path = '${result.stdout}'.trim();
    if (path.isEmpty) {
      return null;
    }
    return path;
  }, null);
}

/// 画像ファイルを複数選ぶ。キャンセルしたときは空。
Future<List<String>> pickImageFiles() {
  return _oneFileDialog(() async {
    final script =
        r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Filter = '__FILTER__'
$dialog.Multiselect = $true
$dialog.CheckFileExists = $true
$result = $dialog.ShowDialog()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  foreach ($name in $dialog.FileNames) {
    [Console]::Out.WriteLine($name)
  }
}
'''
            .replaceAll('__FILTER__', _l.imageFileFilter);
    final output = await _dialogOutput(script, _l.errPickImage);
    return [
      for (final line in output.split(RegExp(r'\r?\n')))
        if (line.trim().isNotEmpty) line.trim(),
    ];
  }, const []);
}

/// プレビューする PPTX か配置 JSON を選ぶ。キャンセルしたときは null。
Future<String?> pickPreviewFile({String? initialDirectory}) {
  return _oneFileDialog(() async {
    final start = (initialDirectory ?? '').replaceAll("'", "''");
    final script =
        r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = '__TITLE__'
$dialog.Filter = '__FILTER__'
$dialog.CheckFileExists = $true
$dialog.InitialDirectory = '__INITIAL__'
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true
$owner.ShowInTaskbar = $false
$owner.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$owner.StartPosition = 'CenterScreen'
$owner.Size = New-Object System.Drawing.Size(1, 1)
$owner.Opacity = 0.01
$owner.Show()
$owner.Activate()
$result = $dialog.ShowDialog($owner)
$owner.Dispose()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.WriteLine($dialog.FileName)
}
'''
            .replaceAll('__INITIAL__', start)
            .replaceAll('__TITLE__', _l.previewDialogTitle)
            .replaceAll('__FILTER__', _l.previewFileFilter);
    final output = (await _dialogOutput(script, _l.errPickFile)).trim();
    if (output.isEmpty) {
      return null;
    }
    return output;
  }, null);
}

/// タスクファイルを選ぶ。キャンセルしたときは null。
Future<String?> pickTaskFile() {
  return _oneFileDialog(() async {
    final script =
        r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Filter = '__FILTER__'
$dialog.CheckFileExists = $true
$result = $dialog.ShowDialog()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.WriteLine($dialog.FileName)
}
'''
            .replaceAll('__FILTER__', _l.taskFileFilter);
    final output = (await _dialogOutput(script, _l.errPickTask)).trim();
    if (output.isEmpty) {
      return null;
    }
    return output;
  }, null);
}

Future<String> _dialogOutput(String script, String fallback) async {
  final result = await Process.run('powershell.exe', [
    '-NoProfile',
    '-STA',
    '-Command',
    script,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? fallback : message);
  }
  return '${result.stdout}';
}

class FolderRegistration {
  const FolderRegistration({required this.added, required this.skipped});

  final int added;
  final int skipped;
}

FolderRegistration parseFolderRegistration(String output) {
  final match = RegExp(
    r'^registered (\d+) skipped (\d+)$',
  ).firstMatch(output.trim());
  if (match == null) {
    throw FormatException(_l.errRegistrationResult);
  }
  return FolderRegistration(
    added: int.parse(match.group(1)!),
    skipped: int.parse(match.group(2)!),
  );
}

/// フォルダを選ぶ。キャンセルしたときは null。
Future<String?> pickFolder({String? initialDirectory}) {
  return _oneFileDialog(() async {
    final start = (initialDirectory ?? '').replaceAll("'", "''");
    final script =
        r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.FolderBrowserDialog
if ('__INITIAL__' -ne '') { $dialog.SelectedPath = '__INITIAL__' }
$result = $dialog.ShowDialog()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.WriteLine($dialog.SelectedPath)
}
'''
            .replaceAll('__INITIAL__', start);
    final result = await Process.run('powershell.exe', [
      '-NoProfile',
      '-STA',
      '-Command',
      script,
    ]);
    if (result.exitCode != 0) {
      final message = '${result.stderr}'.trim();
      throw FormatException(message.isEmpty ? _l.errPickFolder : message);
    }
    final path = '${result.stdout}'.trim();
    if (path.isEmpty) {
      return null;
    }
    return path;
  }, null);
}

/// テンプレートの PPTX を選ぶ。キャンセルしたときは null。
Future<String?> pickPptxFile({String? initialDirectory}) {
  return _oneFileDialog(() async {
    final start = (initialDirectory ?? '').replaceAll("'", "''");
    final script =
        r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Filter = '__FILTER__'
$dialog.CheckFileExists = $true
if ('__INITIAL__' -ne '') { $dialog.InitialDirectory = '__INITIAL__' }
$result = $dialog.ShowDialog()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.WriteLine($dialog.FileName)
}
'''
            .replaceAll('__INITIAL__', start)
            .replaceAll('__FILTER__', _l.pptxFileFilter);
    final output = (await _dialogOutput(script, _l.errPickFile)).trim();
    if (output.isEmpty) return null;
    return output;
  }, null);
}

Future<String?> pickPptxSavePath(String initialPath) {
  return _oneFileDialog(() async {
    final file = File(initialPath).absolute;
    final script = r'''
Add-Type -AssemblyName System.Windows.Forms
$dialog = New-Object System.Windows.Forms.SaveFileDialog
$dialog.Filter = 'PowerPoint (*.pptx)|*.pptx'
$dialog.DefaultExt = 'pptx'
$dialog.AddExtension = $true
$dialog.OverwritePrompt = $true
$dialog.InitialDirectory = '__DIR__'
$dialog.FileName = '__NAME__'
if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
  [Console]::Out.WriteLine($dialog.FileName)
}
'''.replaceAllMapped(RegExp('__DIR__|__NAME__'), (match) {
      final value = match[0] == '__DIR__' ? file.parent.path : file.uri.pathSegments.last;
      return value.replaceAll("'", "''");
    });
    final output = (await _dialogOutput(script, _l.errPickFile)).trim();
    return output.isEmpty ? null : output;
  }, null);
}

class ReportLayoutOption {
  const ReportLayoutOption({required this.id, required this.name});

  final String id;
  final String name;
}

class ReportPage {
  const ReportPage({
    required this.id,
    required this.name,
    required this.layoutId,
  });

  final String id;
  final String name;
  final String layoutId;
}

class ReportPages {
  const ReportPages({
    required this.pages,
    required this.layouts,
    this.activeId,
  });

  final List<ReportPage> pages;
  final List<ReportLayoutOption> layouts;
  final String? activeId;
}

ReportPages parseReportPages(String projectJson) {
  final decoded = decodeProjectJson(projectJson);
  if (decoded is! Map<String, dynamic>) {
    throw FormatException(_l.errProjectFormat);
  }
  final slides = decoded['slides'];
  final layouts = decoded['layouts'];
  if (slides is List && layouts is List) {
    return ReportPages(
      pages: [
        for (final item in slides)
          if (item is Map)
            ReportPage(
              id: '${item['id']}',
              name: '${item['name']}',
              layoutId: '${item['layoutId']}',
            ),
      ],
      layouts: [
        for (final item in layouts)
          if (item is Map)
            ReportLayoutOption(id: '${item['id']}', name: '${item['name']}'),
      ],
      activeId: decoded['activeSlideId'] == null
          ? null
          : '${decoded['activeSlideId']}',
    );
  }
  final raw = decoded['pages'];
  if (raw is List) {
    final pages = <ReportPage>[];
    final options = <ReportLayoutOption>[];
    var number = 1;
    for (final item in raw) {
      if (item is! Map) {
        continue;
      }
      final layoutId = 'layout-$number';
      options.add(ReportLayoutOption(id: layoutId, name: '${item['name']}'));
      pages.add(
        ReportPage(
          id: '${item['id']}',
          name: '${item['name']}',
          layoutId: layoutId,
        ),
      );
      number += 1;
    }
    final active = decoded['activePageId'];
    return ReportPages(
      pages: pages,
      layouts: options,
      activeId: active == null ? null : '$active',
    );
  }
  final master = decoded['contentMaster'];
  final name = master is Map ? master['name'] : null;
  if (name == null) {
    return const ReportPages(pages: [], layouts: []);
  }
  return ReportPages(
    pages: [
      const ReportPage(id: 'slide-1', name: 'スライド1', layoutId: 'layout-1'),
    ],
    layouts: [ReportLayoutOption(id: 'layout-1', name: '$name')],
    activeId: 'slide-1',
  );
}

/// 開いているプロジェクトへ、別のレイアウトを足す。ファイルは増やさない。
Future<void> addReportLayout({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required int imageCount,
  required String arrangement,
  required String template,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'add-layout',
    projectPath,
    '--images',
    '$imageCount',
    '--arrangement',
    arrangement,
    '--template',
    template,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAddLayout : message);
  }
}

Future<void> addReportSlide({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'add-slide',
    projectPath,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAddSlide : message);
  }
}

Future<void> setReportSlideLayout({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String slideId,
  required String layoutId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'set-slide-layout',
    projectPath,
    slideId,
    layoutId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errChangeSlideLayout : message);
  }
}

Future<void> activateReportLayout({
  required String pythonExecutable,
  required String projectPath,
  required String pageId,
  required String layoutPath,
  required String pptxPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'activate-layout',
    projectPath,
    pageId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.cannotShowSlide : message);
  }
}

Future<void> removeReportLayout({
  required String pythonExecutable,
  required String projectPath,
  required String pageId,
  required String layoutPath,
  required String pptxPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'remove-layout',
    projectPath,
    pageId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errDeleteSlide : message);
  }
}

/// 元の PPTX は変えず、撮像スライドのプレビュー用プロジェクトを作る。
Future<void> openPptxPreview({
  required String pythonExecutable,
  required String pptxPath,
  required String directory,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'open-pptx',
    pptxPath,
    '--out',
    directory,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errPreviewPptx : message);
  }
}

/// 撮像スライドのページタイトルを保存する。
Future<List<String>> registerOrderedAssets({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String payload,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'register-ordered',
    projectPath,
    '--payload',
    payload,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRegisterList : message);
  }
  return [
    for (final line in '${result.stdout}'.split(RegExp(r'\r?\n')))
      if (line.startsWith('asset ')) line.substring('asset '.length).trim(),
  ];
}

Future<void> saveAssignmentRule({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String payload,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'set-assignment-rule',
    projectPath,
    '--payload',
    payload,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSaveAssignment : message);
  }
}

class OrderedCandidate {
  const OrderedCandidate({
    required this.slideOrdinal,
    required this.slideId,
    required this.frameIndex,
    required this.elementId,
    required this.itemNumber,
    required this.assetId,
    required this.assetName,
    required this.status,
    required this.label,
    required this.reason,
    this.caption = '',
  });

  final int slideOrdinal;
  final String slideId;
  final int frameIndex;
  final String elementId;
  final int itemNumber;
  final String? assetId;
  final String assetName;
  final String status;
  final String label;
  final String reason;
  final String caption;

  String get key => '$slideOrdinal:$frameIndex';
}

class OrderedLabel {
  const OrderedLabel({
    required this.slideOrdinal,
    required this.target,
    required this.kind,
    required this.text,
    required this.status,
    required this.reason,
  });

  final int slideOrdinal;
  final String target;
  final String kind;
  final String text;
  final String status;
  final String reason;
}

class OrderedProposal {
  const OrderedProposal({
    required this.warnings,
    required this.candidates,
    this.labels = const [],
    this.slidesToAdd = 0,
  });

  final List<String> warnings;
  final List<OrderedCandidate> candidates;
  final List<OrderedLabel> labels;
  final int slidesToAdd;
}

OrderedProposal parseOrderedProposal(String stdout) {
  final line = stdout
      .split(RegExp(r'\r?\n'))
      .map((item) => item.trim())
      .lastWhere((item) => item.startsWith('{'), orElse: () => '');
  if (line.isEmpty) {
    return const OrderedProposal(warnings: [], candidates: []);
  }
  final decoded = jsonDecode(line);
  if (decoded is! Map) {
    throw FormatException(_l.errReadCandidates);
  }
  final warnings = [
    for (final item in decoded['warnings'] as List? ?? const [])
      item.toString(),
  ];
  final candidates = <OrderedCandidate>[];
  for (final item in decoded['candidates'] as List? ?? const []) {
    if (item is! Map) {
      continue;
    }
    candidates.add(
      OrderedCandidate(
        slideOrdinal: (item['slideOrdinal'] as num).toInt(),
        slideId: item['slideId']?.toString() ?? '',
        frameIndex: (item['frameIndex'] as num).toInt(),
        elementId: item['elementId']?.toString() ?? '',
        itemNumber: (item['itemNumber'] as num).toInt(),
        assetId: item['assetId']?.toString(),
        assetName: item['assetName']?.toString() ?? '',
        status: item['status']?.toString() ?? '',
        label: item['label']?.toString() ?? '',
        reason: item['reason']?.toString() ?? '',
        caption: item['caption']?.toString() ?? '',
      ),
    );
  }
  final labels = <OrderedLabel>[];
  for (final item in decoded['labels'] as List? ?? const []) {
    if (item is! Map) {
      continue;
    }
    labels.add(
      OrderedLabel(
        slideOrdinal: (item['slideOrdinal'] as num?)?.toInt() ?? 0,
        target: item['target']?.toString() ?? '',
        kind: item['kind']?.toString() ?? '',
        text: item['text']?.toString() ?? '',
        status: item['status']?.toString() ?? '',
        reason: item['reason']?.toString() ?? '',
      ),
    );
  }
  return OrderedProposal(
    warnings: warnings,
    candidates: candidates,
    labels: labels,
    slidesToAdd: (decoded['slidesToAdd'] as num?)?.toInt() ?? 0,
  );
}

Future<OrderedProposal> expandAssignment({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String payload,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'expand-assignment',
    projectPath,
    '--payload',
    payload,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSpreadSlides : message);
  }
  return parseOrderedProposal('${result.stdout}');
}

Future<OrderedProposal> proposeOrderedAssignment({
  required String pythonExecutable,
  required String projectPath,
  required String group,
  required String task,
  required String listName,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'propose-ordered',
    projectPath,
    '--group',
    group,
    '--task',
    task,
    '--list-name',
    listName,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errMakeCandidates : message);
  }
  return parseOrderedProposal('${result.stdout}');
}

Future<void> acceptOrderedAssignment({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String group,
  required String task,
  required String listName,
  int? ordinal,
  int? frame,
  bool createSlides = true,
  bool overwriteLabels = false,
}) async {
  final arguments = <String>[
    '-m',
    'smart_report_builder.roi_edit',
    'accept-ordered',
    projectPath,
    '--group',
    group,
    '--task',
    task,
    '--list-name',
    listName,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
    '--create-slides',
    createSlides ? 'yes' : 'no',
    '--overwrite-labels',
    overwriteLabels ? 'yes' : 'no',
  ];
  if (ordinal != null && frame != null) {
    arguments.addAll(['--ordinal', '$ordinal', '--frame', '$frame']);
  }
  final result = await runReportCommand(pythonExecutable, arguments);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errApplyCandidates : message);
  }
}

Future<void> setSlideFinding({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  required String text,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'set-finding',
    projectPath,
    '--element',
    elementId,
    '--text',
    text,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errApplyFinding : message);
  }
}

Future<void> setReportPageTitle({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String title,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'set-page-title',
    projectPath,
    '--text',
    title,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSavePageTitle : message);
  }
}

/// 画像を割り当てない新しいプロジェクトを、選んだフォルダへ作る。
Future<void> createReportProject({
  required String pythonExecutable,
  required String directory,
  required int imageCount,
  required String arrangement,
  required String template,
  String paper = '16x9',
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'new-project',
    directory,
    '--images',
    '$imageCount',
    '--arrangement',
    arrangement,
    '--template',
    template,
    '--paper',
    paper,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errCreateProject : message);
  }
}

class LayoutProposal {
  const LayoutProposal({
    required this.id,
    required this.selected,
    required this.name,
    required this.reason,
  });

  final String id;
  final bool selected;
  final String name;
  final String reason;
}

List<LayoutProposal> parseLayoutProposals(String stdout) {
  final proposals = <LayoutProposal>[];
  for (final line in stdout.split(RegExp(r'\r?\n'))) {
    final parts = line.split('\t');
    if (parts.length < 4 || parts[0].isEmpty) {
      continue;
    }
    proposals.add(
      LayoutProposal(
        id: parts[0],
        selected: parts[1] == 'selected',
        name: parts[2],
        reason: parts.sublist(3).join('\t'),
      ),
    );
  }
  return proposals;
}

Future<List<LayoutProposal>> loadLayoutProposals({
  required String pythonExecutable,
  required String projectPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'variants',
    projectPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errReadLayoutProposal : message);
  }
  return parseLayoutProposals('${result.stdout}');
}

Future<void> applyLayoutProposal({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String variantId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'apply-variant',
    projectPath,
    variantId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(
      message.isEmpty ? _l.errApplyLayoutProposal : message,
    );
  }
}

Future<void> captureMasterRoi({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'master-roi',
    projectPath,
    roiId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errCreateMasterRoi : message);
  }
}

Future<void> applyMasterRoi({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String masterId,
  required String elementId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'apply-master',
    projectPath,
    masterId,
    elementId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errExpandMasterRoi : message);
  }
}

Future<void> addMeasurementTable({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'add-table',
    projectPath,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAddTable : message);
  }
}

Future<void> addTableRow({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'add-table-row',
    projectPath,
    elementId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAddRow : message);
  }
}

Future<void> addTableColumn({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'add-table-column',
    projectPath,
    elementId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAddColumn : message);
  }
}

Future<void> resizeImageFrame({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  required SlideRect normalized,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'resize-frame',
    projectPath,
    elementId,
    normalized.x.toString(),
    normalized.y.toString(),
    normalized.width.toString(),
    normalized.height.toString(),
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errTransformFrame : message);
  }
}

Future<void> arrangeRoiZooms({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String arrangement,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'arrange-zooms',
    projectPath,
    '--arrangement',
    arrangement,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errArrangeZoom : message);
  }
}

Future<String> addImageFrame({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'add-frame',
    projectPath,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAddFrame : message);
  }
  final line = '${result.stdout}'.trim();
  final match = RegExp(r'^frame\s+(\S+)$').firstMatch(line);
  if (match == null) {
    throw FormatException(_l.errAddFrame);
  }
  return match.group(1)!;
}

Future<void> removeImageFrame({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'remove-frame',
    projectPath,
    elementId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errDeleteFrame : message);
  }
}

Future<List<String>> splitImageFrame({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  String arrangement = 'left-right',
  String? slideId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'split-frame',
    projectPath,
    elementId,
    '--arrangement',
    arrangement,
    if (slideId != null && slideId.isNotEmpty) ...['--slide', slideId],
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSplitFrame : message);
  }
  final line = '${result.stdout}'.trim();
  final match = RegExp(r'^split\s+(.+)$').firstMatch(line);
  if (match == null) {
    throw FormatException(_l.errSplitFrame);
  }
  return match
      .group(1)!
      .split(RegExp(r'\s+'))
      .where((item) => item.isNotEmpty)
      .toList();
}

Future<String> mergeImageFrames({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required List<String> elementIds,
  String? slideId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'merge-frames',
    projectPath,
    ...elementIds,
    if (slideId != null && slideId.isNotEmpty) ...['--slide', slideId],
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errMergeFrames : message);
  }
  final line = '${result.stdout}'.trim();
  final match = RegExp(r'^merged\s+(\S+)$').firstMatch(line);
  if (match == null) {
    throw FormatException(_l.errMergeFrames);
  }
  return match.group(1)!;
}

Future<void> setImageFrameKind({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  required String kind,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'set-frame-kind',
    projectPath,
    elementId,
    '--kind',
    kind,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errChangeImageKind : message);
  }
}

Future<String> createDataset({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String name,
  required List<String> assetIds,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'create-dataset',
    projectPath,
    '--name',
    name,
    ...assetIds,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errCreateGroup : message);
  }
  final line = '${result.stdout}'.trim();
  final match = RegExp(r'^dataset\s+(\S+)$').firstMatch(line);
  if (match == null) {
    throw FormatException(_l.errCreateGroup);
  }
  return match.group(1)!;
}

Future<void> addDatasetAsset({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String datasetId,
  required String assetId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'add-dataset-asset',
    projectPath,
    datasetId,
    assetId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAddToGroup : message);
  }
}

Future<void> removeDatasetAsset({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String datasetId,
  required String assetId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'remove-dataset-asset',
    projectPath,
    datasetId,
    assetId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRemoveFromGroup : message);
  }
}

Future<void> setTableCell({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  required int row,
  required int column,
  required String text,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'set-table-cell',
    projectPath,
    elementId,
    '$row',
    '$column',
    '--text',
    text,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSaveCell : message);
  }
}

/// フォルダ以下の画像を素材として登録する。サブフォルダも含む。枠へは割り当てない。
Future<FolderRegistration> registerFolderImages({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String folderPath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'register-folder',
    projectPath,
    folderPath,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errRegisterImage : message);
  }
  return parseFolderRegistration('${result.stdout}');
}

/// 未割当の素材の記録を削除する。元ファイルは残す。
Future<void> removeUnusedAsset({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String assetId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'remove-asset',
    projectPath,
    assetId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errDeleteAssetRecord : message);
  }
}

/// すでに枠へ割り当てた素材を、別の通常表示の画像枠でも使う。
Future<void> shareRegisteredAsset({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  required String assetId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'share-asset',
    projectPath,
    elementId,
    assetId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errShareAsset : message);
  }
}

/// 登録済みで未割当の素材を、通常表示の画像枠へ割り当てる。
Future<void> assignRegisteredAsset({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  required String assetId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'assign-asset',
    projectPath,
    elementId,
    assetId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAssignAsset : message);
  }
}

/// 通常表示の画像枠へ画像ファイルを割り当て、配置と PPTX を計算し直す。
Future<void> assignFrameImage({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
  required String imagePath,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'assign',
    projectPath,
    elementId,
    imagePath,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errAssignImage : message);
  }
}

/// 通常表示の画像枠から素材の割当を外し、配置と PPTX を計算し直す。
Future<void> clearFrameImage({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String elementId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'unassign',
    projectPath,
    elementId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errUnassignImage : message);
  }
}

/// 注釈枠の左上をスライドポイントで保存し、配置と PPTX を計算し直す。
Future<void> placeRoiNote({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
  required SlideRect frame,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'place-note',
    projectPath,
    roiId,
    _number(frame.x),
    _number(frame.y),
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSaveNotePosition : message);
  }
}

/// 保存した注釈のずれを消し、自動配置で配置と PPTX を計算し直す。
Future<void> resetRoiNote({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'reset-note',
    projectPath,
    roiId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errResetNotePosition : message);
  }
}

/// 選択した ROI の注釈だけを変え、配置と PPTX を計算し直す。
Future<void> setRoiNote({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
  required String note,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'annotate',
    projectPath,
    roiId,
    '--text',
    note.trim(),
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSaveRoiNote : message);
  }
}

/// 指定した ROI をプロジェクトから外し、配置と PPTX を計算し直す。
Future<void> deleteRoi({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    'delete',
    projectPath,
    roiId,
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errDeleteRoi : message);
  }
}

/// 正規化座標を Python に渡し、プロジェクト・配置・PPTX を書き直す。
Future<void> persistNormalizedRoi({
  required String pythonExecutable,
  required String projectPath,
  required String layoutPath,
  required String pptxPath,
  required String roiId,
  required SlideRect normalized,
}) async {
  final result = await runReportCommand(pythonExecutable, [
    '-m',
    'smart_report_builder.roi_edit',
    projectPath,
    roiId,
    _number(normalized.x),
    _number(normalized.y),
    _number(normalized.width),
    _number(normalized.height),
    '--layout',
    layoutPath,
    '--pptx',
    pptxPath,
  ]);
  if (result.exitCode != 0) {
    final message = '${result.stderr}'.trim();
    throw FormatException(message.isEmpty ? _l.errSaveRoi : message);
  }
}

/// 配置 JSON・カレント・実行ファイルの近くにある Python。
/// 開発時はリポジトリの `.venv`、配布物は `app/` の親にある `.venv` か `python/` を使う。
String? pythonExecutableNearLayout(String layoutPath) => findPythonExecutable(
  layoutPath,
  currentDirectory: Directory.current,
  executablePath: Platform.resolvedExecutable,
);

String? findPythonExecutable(
  String layoutPath, {
  required Directory currentDirectory,
  required String executablePath,
}) {
  final executableDirectory = File(executablePath).parent;
  final roots = <Directory>[
    File(layoutPath).parent.parent,
    currentDirectory.parent,
    currentDirectory,
    executableDirectory.parent,
    executableDirectory,
  ];
  final seen = <String>{};
  for (final root in roots) {
    final key = root.path.toLowerCase();
    if (!seen.add(key)) {
      continue;
    }
    final found = _pythonInRoot(root);
    if (found != null) {
      return found;
    }
  }

  // Flutter のビルド出力を直接起動した場合も、開発用リポジトリの .venv を使う。
  // <repo>/preview/build/windows/<arch>/runner/<Debug|Profile|Release>/...
  final parts = executableDirectory.absolute.path.split(RegExp(r'[\\/]'));
  if (parts.length >= 7) {
    final n = parts.length;
    final mode = parts[n - 1].toLowerCase();
    if (parts[n - 6].toLowerCase() == 'preview' &&
        parts[n - 5].toLowerCase() == 'build' &&
        parts[n - 4].toLowerCase() == 'windows' &&
        parts[n - 2].toLowerCase() == 'runner' &&
        const {'debug', 'profile', 'release'}.contains(mode)) {
      final repository = Directory(
        parts.sublist(0, n - 6).join(Platform.pathSeparator),
      );
      final source = Directory(
        [repository.path, 'src', 'smart_report_builder'].join(
          Platform.pathSeparator,
        ),
      );
      if (source.existsSync()) {
        return _pythonInRoot(repository);
      }
    }
  }
  return null;
}

String? _pythonInRoot(Directory root) {
  final venv = File(
    [
      root.path,
      '.venv',
      'Scripts',
      'python.exe',
    ].join(Platform.pathSeparator),
  );
  if (venv.existsSync()) {
    return venv.path;
  }
  final embedded = File(
    [root.path, 'python', 'python.exe'].join(Platform.pathSeparator),
  );
  if (embedded.existsSync()) {
    return embedded.path;
  }
  return null;
}

String _number(double value) => value.toStringAsFixed(8);
