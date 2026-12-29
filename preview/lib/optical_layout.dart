import 'dart:convert';
import 'dart:io';

/// 配置パターン。コアの PATTERNS と同じ並び。
const opticalLayoutPatterns = [
  '並列',
  '対向(上下)',
  '対向(左右)',
  '直角',
  'V字',
  'T字(側面)',
  'T字(上面)',
  'Y字(側面)',
  'Y字(上面)',
  'X字(側面)',
  'X字(上面)',
  'X字斜め(側面)',
  'X字斜め(上面)',
  '自由配置',
  '自由配置(上面)',
];

List<String> patternsForCameraCount(int count) {
  const base = ['並列', '対向(上下)', '対向(左右)', '直角', 'V字'];
  if (count <= 2) return [...base, '自由配置', '自由配置(上面)'];
  if (count == 3) {
    return [...base, 'T字(側面)', 'T字(上面)', 'Y字(側面)', 'Y字(上面)', '自由配置', '自由配置(上面)'];
  }
  if (count == 4) {
    return [...base, 'X字(側面)', 'X字(上面)', 'X字斜め(側面)', 'X字斜め(上面)', '自由配置', '自由配置(上面)'];
  }
  return ['並列', '自由配置', '自由配置(上面)'];
}

bool isTopPattern(String pattern) => pattern.endsWith('(上面)');

const opticalLayoutFileName = 'optical_layout.json';

/// 案件作業フォルダ名。編集データと光学仕様をここに集約する。
const smartReportWorkspaceName = '.smart-report';

/// 光学仕様の保存先（`.smart-report/optical_layout.json`）。
String opticalLayoutSpecPath(String reportDirectory) =>
    '$reportDirectory${Platform.pathSeparator}$smartReportWorkspaceName'
    '${Platform.pathSeparator}$opticalLayoutFileName';

/// 旧形式の保存先（評価フォルダ直下）。移行用。
String legacyOpticalLayoutSpecPath(String reportDirectory) =>
    '$reportDirectory${Platform.pathSeparator}$opticalLayoutFileName';

/// 光学仕様パスを決め、直下に残っていた旧ファイルがあれば `.smart-report` へ移す。
Future<String> resolveOpticalLayoutSpecPath(String reportDirectory) async {
  final preferred = File(opticalLayoutSpecPath(reportDirectory));
  final legacy = File(legacyOpticalLayoutSpecPath(reportDirectory));
  await preferred.parent.create(recursive: true);
  if (!await preferred.exists() && await legacy.exists()) {
    try {
      await legacy.rename(preferred.path);
    } on FileSystemException {
      await legacy.copy(preferred.path);
      await legacy.delete();
    }
  } else if (await preferred.exists() && await legacy.exists()) {
    await legacy.delete();
  }
  return preferred.path;
}

const opticalBaseWork = 'ワーク';

const opticalLightXyWork = 'work';
const opticalLightXyCamera = 'camera';

String normalizeLightXyOrigin(String? raw) {
  return raw == opticalLightXyCamera ? opticalLightXyCamera : opticalLightXyWork;
}

/// カメラの取り付け向き。0、90、180 以外は通常。
int normalizeCameraOrientation(int? raw) {
  if (raw == 90 || raw == 180) return raw!;
  return 0;
}

/// 照明種類を front / backlight に揃える（旧 coaxial / other も front）。
String normalizeLightKind(String? raw) {
  switch ((raw ?? '').trim().toLowerCase()) {
    case 'backlight':
    case 'バックライト':
    case '面照明':
      return 'backlight';
    case 'front':
    case 'フロント':
    case 'coaxial':
    case '同軸':
    case 'other':
    case 'その他':
    case '':
      return 'front';
    default:
      return 'front';
  }
}

/// 機器リストから作るカメラレイアウトの入力。空欄は null（自動）。
class OpticalSpec {
  OpticalSpec({
    this.schemaVersion = 1,
    this.workWidthMm = 60,
    this.scale,
    this.showSettings = true,
    this.showLwd = true,
    this.showWd = true,
    this.svgRoot,
    Map<String, String>? appearance,
    List<OpticalStage>? stages,
    List<OpticalCamera>? cameras,
    List<OpticalLight>? lights,
  }) : appearance = appearance ?? {},
       stages = stages ?? [],
       cameras = cameras ?? [],
       lights = lights ?? [];

  int schemaVersion;
  double workWidthMm;
  double? scale;
  bool showSettings;
  /// 正面図に照明の LWD 寸法線を描く（省略時 true）。
  bool showLwd;
  /// 正面図にカメラの WD 寸法線を描く（省略時 true）。
  bool showWd;
  String? svgRoot;
  /// 寸法線色など（設定ウインドウから）。空ならコアの既定色。
  final Map<String, String> appearance;
  final List<OpticalStage> stages;
  final List<OpticalCamera> cameras;
  final List<OpticalLight> lights;

  List<OpticalCamera> camerasOf(String stage) {
    return cameras.where((camera) => camera.stage == stage).toList();
  }

  List<OpticalLight> lightsOf(String stage) {
    return lights.where((light) => light.stage == stage).toList();
  }

  OpticalStage? stageNamed(String name) {
    for (final stage in stages) {
      if (stage.name == name) return stage;
    }
    return null;
  }

  factory OpticalSpec.fromJson(Map<String, dynamic> json) {
    return OpticalSpec(
      schemaVersion: _asInt(json['schema_version']) ?? 1,
      workWidthMm: _asDouble(json['work_width_mm']) ?? 60,
      scale: _asDouble(json['scale']),
      showSettings: json['show_settings'] != false,
      showLwd: json['show_lwd'] != false,
      showWd: json['show_wd'] != false,
      svgRoot: _asString(json['svg_root']),
      appearance: _asStringMap(json['appearance']),
      stages: _asMapList(json['stages']).map(OpticalStage.fromJson).toList(),
      cameras: _asMapList(json['cameras']).map(OpticalCamera.fromJson).toList(),
      lights: _asMapList(json['lights']).map(OpticalLight.fromJson).toList(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'schema_version': schemaVersion,
      'work_width_mm': workWidthMm,
      'scale': scale,
      'show_settings': showSettings,
      'show_lwd': showLwd,
      'show_wd': showWd,
      'svg_root': svgRoot,
      if (appearance.isNotEmpty) 'appearance': appearance,
      'stages': stages.map((stage) => stage.toJson()).toList(),
      'cameras': cameras.map((camera) => camera.toJson()).toList(),
      'lights': lights.map((light) => light.toJson()).toList(),
    };
  }

  OpticalSpec withEquipment(OpticalSpec equipment) {
    final previousCameras = {
      for (final camera in cameras) (camera.stage, camera.id, camera.cameraModel, camera.lensModel): camera,
    };
    final previousLights = {
      for (final light in lights) (light.stage, light.id, light.model): light,
    };
    for (final camera in equipment.cameras) {
      final previous = previousCameras[(camera.stage, camera.id, camera.cameraModel, camera.lensModel)];
      if (previous == null) continue;
      camera.tiltDeg = previous.tiltDeg;
      camera.wdMm = previous.wdMm;
      camera.offsetXMm = previous.offsetXMm;
      camera.orientation = previous.orientation;
    }
    for (final light in equipment.lights) {
      final previous = previousLights[(light.stage, light.id, light.model)];
      if (previous == null) continue;
      light.distanceMm = previous.distanceMm;
      light.angleDeg = previous.angleDeg;
      light.xMm = previous.xMm;
      light.yMm = previous.yMm;
      light.topAngleDeg = previous.topAngleDeg;
      light.kind = previous.kind;
      if (previous.base == opticalBaseWork ||
          equipment.camerasOf(light.stage).any((camera) => camera.id == previous.base)) {
        light.base = previous.base;
      }
    }
    return OpticalSpec(
      schemaVersion: equipment.schemaVersion, workWidthMm: workWidthMm, scale: scale,
      showSettings: showSettings, showLwd: showLwd, showWd: showWd,
      svgRoot: equipment.svgRoot, appearance: Map.of(appearance),
      stages: [for (final stage in equipment.stages) stageNamed(stage.name) ?? stage],
      cameras: equipment.cameras, lights: equipment.lights,
    );
  }

  Set<String> get equipmentLabels => {
    for (final camera in cameras) '${camera.stage} · ${camera.id} · ${camera.cameraModel} · ${camera.lensModel}',
    for (final light in lights) '${light.stage} · ${light.id} · ${light.model}',
  };

  void applyAppearance(Map<String, String> colors) {
    appearance
      ..clear()
      ..addAll({
        for (final entry in colors.entries)
          if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim(),
      });
  }

  String toJsonText() {
    return '${const JsonEncoder.withIndent('  ').convert(toJson())}\n';
  }
}

class OpticalStage {
  OpticalStage({
    required this.name,
    this.pattern = '並列',
    List<double>? params,
    List<String>? views,
    this.workWidthMm,
    this.slideName,
    this.areaPt,
    this.lightXyOrigin = opticalLightXyWork,
  }) : params = params ?? [],
       views = views ?? ['front'];

  String name;
  String pattern;
  List<double> params;
  List<String> views;
  double? workWidthMm;
  String? slideName;
  List<double>? areaPt;
  String lightXyOrigin;

  bool get showsFront => views.contains('front');
  bool get showsTop => views.contains('top');
  bool get showsRear => views.contains('rear');

  factory OpticalStage.fromJson(Map<String, dynamic> json) {
    final area = json['area_pt'];
    return OpticalStage(
      name: _asString(json['name']) ?? '',
      pattern: _asString(json['pattern']) ?? '並列',
      params: _asDoubleList(json['params']),
      views: _asStringList(json['views']).isEmpty
          ? ['front']
          : _asStringList(json['views']),
      workWidthMm: _asDouble(json['work_width_mm']),
      slideName: _asString(json['slide_name']),
      areaPt: area == null ? null : _asDoubleList(area),
      lightXyOrigin: normalizeLightXyOrigin(_asString(json['light_xy_origin'])),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'pattern': pattern,
      'params': params,
      'views': views,
      'work_width_mm': workWidthMm,
      'slide_name': slideName,
      'area_pt': areaPt,
      'light_xy_origin': lightXyOrigin,
    };
  }

  void setView(String view, bool enabled) {
    final next = [...views];
    if (enabled) {
      if (!next.contains(view)) {
        if (view == 'front') {
          next.insert(0, view);
        } else {
          next.add(view);
        }
      }
    } else {
      next.remove(view);
      if (next.isEmpty) next.add('front');
    }
    views = next;
  }
}

class OpticalCamera {
  OpticalCamera({
    required this.id,
    required this.stage,
    required this.cameraModel,
    required this.lensModel,
    this.cameraFig = 1,
    this.cableModel,
    this.tableCableModel,
    this.wdMm,
    this.wdCatalogMm,
    this.tiltDeg,
    this.offsetXMm,
    this.azimuthDeg,
    this.offsetYMm,
    this.orientation = 0,
    List<String>? flags,
  }) : flags = flags ?? [];

  String id;
  String stage;
  String cameraModel;
  String lensModel;
  int cameraFig;
  String? cableModel;
  String? tableCableModel;
  double? wdMm;
  double? wdCatalogMm;
  double? tiltDeg;
  double? offsetXMm;
  double? azimuthDeg;
  double? offsetYMm;

  /// 取り付け向き(光軸まわり)。0 = 通常、90 = 90° 回転、180 = 反転。
  int orientation;
  List<String> flags;

  factory OpticalCamera.fromJson(Map<String, dynamic> json) {
    return OpticalCamera(
      id: _asString(json['id']) ?? '',
      stage: _asString(json['stage']) ?? '',
      cameraModel: _asString(json['camera_model']) ?? '',
      lensModel: _asString(json['lens_model']) ?? '',
      cameraFig: _asInt(json['camera_fig']) ?? 1,
      cableModel: json['cable_model'] == null
          ? null
          : json['cable_model'].toString(),
      tableCableModel: _asString(json['table_cable_model']),
      wdMm: _asDouble(json['wd_mm']),
      wdCatalogMm: _asDouble(json['wd_catalog_mm']),
      tiltDeg: _asDouble(json['tilt_deg']),
      offsetXMm: _asDouble(json['offset_x_mm']),
      azimuthDeg: _asDouble(json['azimuth_deg']),
      offsetYMm: _asDouble(json['offset_y_mm']),
      orientation: normalizeCameraOrientation(_asInt(json['orientation'])),
      flags: _asStringList(json['flags']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'stage': stage,
      'camera_model': cameraModel,
      'lens_model': lensModel,
      'camera_fig': cameraFig,
      'cable_model': cableModel,
      'table_cable_model': tableCableModel,
      'wd_mm': wdMm,
      'wd_catalog_mm': wdCatalogMm,
      'tilt_deg': tiltDeg,
      'offset_x_mm': offsetXMm,
      'azimuth_deg': azimuthDeg,
      'offset_y_mm': offsetYMm,
      'orientation': orientation,
      'flags': flags,
    };
  }
}

class OpticalLight {
  OpticalLight({
    required this.id,
    required this.stage,
    required this.model,
    this.base = opticalBaseWork,
    this.fig = 1,
    this.kind = 'front',
    this.distanceMm,
    this.angleDeg,
    this.xMm,
    this.yMm,
    this.topAngleDeg,
    this.tableModel,
    this.name = '',
    List<String>? flags,
  }) : flags = flags ?? [];

  String id;
  String stage;
  String model;
  String base;
  int fig;
  String kind;
  double? distanceMm;
  double? angleDeg;
  double? xMm;
  double? yMm;
  double? topAngleDeg;
  String? tableModel;
  String name;
  List<String> flags;

  factory OpticalLight.fromJson(Map<String, dynamic> json) {
    return OpticalLight(
      id: _asString(json['id']) ?? '',
      stage: _asString(json['stage']) ?? '',
      model: _asString(json['model']) ?? '',
      base: _asString(json['base']) ?? opticalBaseWork,
      fig: _asInt(json['fig']) ?? 1,
      kind: normalizeLightKind(_asString(json['kind'])),
      distanceMm: _asDouble(json['distance_mm']),
      angleDeg: _asDouble(json['angle_deg']),
      xMm: _asDouble(json['x_mm']),
      yMm: _asDouble(json['y_mm']),
      topAngleDeg: _asDouble(json['top_angle_deg']),
      tableModel: _asString(json['table_model']),
      name: _asString(json['name']) ?? '',
      flags: _asStringList(json['flags']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'stage': stage,
      'model': model,
      'base': base,
      'fig': fig,
      'kind': kind,
      'distance_mm': distanceMm,
      'angle_deg': angleDeg,
      'x_mm': xMm,
      'y_mm': yMm,
      'top_angle_deg': topAngleDeg,
      'table_model': tableModel,
      'name': name,
      'flags': flags,
    };
  }
}

class ResolvedCamera {
  const ResolvedCamera({
    this.tiltDeg,
    this.wdMm,
    this.wdSource = '',
    this.offsetXMm,
    this.focusXMm,
    this.focusYMm,
  });

  final double? tiltDeg;
  final double? wdMm;
  final String wdSource;
  final double? offsetXMm;
  final double? focusXMm;
  final double? focusYMm;
}

/// 基準を替えても照明の実位置は変えず、入力済みの X/Y だけ新しい原点へ換算する。
void rebaseLightXy({
  required OpticalLight light,
  required String fromOrigin,
  required String toOrigin,
  required double focusX,
  required double focusY,
}) {
  if (fromOrigin == toOrigin) return;
  double originX(String origin) =>
      origin == opticalLightXyCamera && light.base != opticalBaseWork ? focusX : 0;
  double originY(String origin) =>
      origin == opticalLightXyCamera && light.base != opticalBaseWork ? focusY : 0;
  if (light.xMm != null) {
    light.xMm = light.xMm! + originX(fromOrigin) - originX(toOrigin);
  }
  if (light.yMm != null) {
    light.yMm = light.yMm! + originY(fromOrigin) - originY(toOrigin);
  }
}

class ResolvedLight {
  const ResolvedLight({
    this.distanceMm,
    this.lwdMm,
    this.lwdSource = '',
    this.angleDeg,
    this.topXMm,
    this.topYMm,
    this.topAngleDeg,
  });

  final double? distanceMm;
  /// プレビューの確定 LWD（空欄セルの薄い表示用）。
  final double? lwdMm;
  final String lwdSource;
  final double? angleDeg;
  /// 平面図の照明中心。空欄セルの薄い表示用。
  final double? topXMm;
  final double? topYMm;
  final double? topAngleDeg;

  /// 空欄ヒントに出す値。lwd_mm があれば優先し、なければ distance_mm。
  double? get resolvedLwdMm => lwdMm ?? distanceMm;
}

class StagePreview {
  const StagePreview({
    required this.notes,
    required this.cameras,
    required this.lights,
    this.pngPath,
    this.scale,
  });

  final String? pngPath;
  final List<String> notes;
  final Map<String, ResolvedCamera> cameras;
  final Map<String, ResolvedLight> lights;
  final double? scale;

  factory StagePreview.fromJson(Map<String, dynamic> json, {String? pngPath}) {
    final cameras = <String, ResolvedCamera>{};
    for (final item in _asMapList(json['cameras'])) {
      final id = _asString(item['id']);
      if (id == null) continue;
      cameras[id] = ResolvedCamera(
        tiltDeg: _asDouble(item['tilt_deg']),
        wdMm: _asDouble(item['wd_mm']),
        wdSource: _asString(item['wd_source']) ?? '',
        offsetXMm: _asDouble(item['offset_x_mm']),
        focusXMm: _focusComponent(item['focus'], 0) ?? _asDouble(item['offset_x_mm']),
        focusYMm: _focusComponent(item['focus'], 1) ?? 0,
      );
    }
    final lights = <String, ResolvedLight>{};
    for (final item in _asMapList(json['lights'])) {
      final id = _asString(item['id']);
      if (id == null) continue;
      lights[id] = ResolvedLight(
        distanceMm: _asDouble(item['distance_mm']),
        lwdMm: _asDouble(item['lwd_mm']),
        lwdSource: _asString(item['lwd_source']) ?? '',
        angleDeg: _asDouble(item['angle_deg']),
        topXMm: _asDouble(item['top_x_mm']),
        topYMm: _asDouble(item['top_y_mm']),
        topAngleDeg: _asDouble(item['top_angle_deg']),
      );
    }
    return StagePreview(
      pngPath: pngPath ?? _asString(json['png']),
      notes: _asStringList(json['notes']),
      cameras: cameras,
      lights: lights,
      scale: _asDouble(json['scale_pt_per_mm']),
    );
  }
}

class FilledLayoutSlide {
  const FilledLayoutSlide({
    required this.stage,
    required this.slide,
    required this.index,
    required this.created,
    required this.notes,
    this.scale,
  });

  final String stage;
  final String slide;
  final int index;
  final double? scale;
  final bool created;
  final List<String> notes;

  factory FilledLayoutSlide.fromJson(Map<String, dynamic> json) {
    return FilledLayoutSlide(
      stage: _asString(json['stage']) ?? '',
      slide: _asString(json['slide']) ?? '',
      index: _asInt(json['index']) ?? 0,
      scale: _asDouble(json['scale']),
      created: json['created'] == true,
      notes: _asStringList(json['notes']),
    );
  }
}

class OpticalCommandResult {
  const OpticalCommandResult(this.exitCode, this.stdout, this.stderr);

  final int exitCode;
  final String stdout;
  final String stderr;
}

typedef OpticalRunner = Future<OpticalCommandResult> Function(List<String> args);

class OpticalLayoutException implements Exception {
  OpticalLayoutException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 全角数字を半角にして、空欄は null にする。
double? parseOptionalNumber(String raw) {
  final text = normalizeNumberText(raw);
  if (text.isEmpty) return null;
  final value = double.tryParse(text);
  return value != null && value.isFinite ? value : null;
}

bool invalidOpticalNumber(String raw) =>
    raw.trim().isNotEmpty && parseOptionalNumber(raw) == null;

String normalizeNumberText(String raw) {
  const full = '０１２３４５６７８９．－＋';
  const half = '0123456789.-+';
  final buffer = StringBuffer();
  for (final rune in raw.trim().runes) {
    final ch = String.fromCharCode(rune);
    if (ch == ' ' || ch == '　' || ch == ',') continue;
    final index = full.indexOf(ch);
    buffer.write(index >= 0 ? half[index] : ch);
  }
  return buffer.toString();
}

String formatOptionalNumber(double? value) {
  if (value == null) return '';
  var text = value.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  if (text == '-0') return '0';
  return text;
}

/// パターンが空欄のカメラに使う既定角度。コアの apply_pattern と同じ。
List<double> defaultAngles(String pattern, int count) {
  if (count <= 0) return const [];
  late final List<double> base;
  switch (pattern) {
    case '対向(上下)':
      base = [0, 180];
    case '対向(左右)':
      base = [-90, 90];
    case '直角':
      base = [0, 90];
    case 'V字':
      if (count <= 2) {
        base = [0, 30];
      } else {
        return [
          for (var index = 1; index <= count; index++)
            (index - (count + 1) / 2) * 30,
        ];
      }
    case 'T字(側面)':
      base = [0, -90, 90];
    case 'Y字(側面)':
      base = [0, 135, -135];
    case 'X字(側面)':
      base = [0, 90, 180, -90];
    case 'X字斜め(側面)':
      base = [45, 135, -135, -45];
    case 'T字(上面)':
      base = [180, -90, 90];
    case 'Y字(上面)':
      base = [0, 120, 240];
    case 'X字(上面)':
      base = [0, 90, 180, 270];
    case 'X字斜め(上面)':
      base = [45, 135, 225, 315];
    case '自由配置(上面)':
      return [for (var index = 0; index < count; index++) index * (360 / count)];
    default:
      base = List<double>.filled(count, 0);
  }
  return [
    for (var index = 0; index < count; index++)
      index < base.length ? base[index] : base.last,
  ];
}

/// 全部空欄なら自動（空リスト）。一部だけ入っていれば、空欄は既定角度で埋める。
List<double> encodeStageAngles(List<String> fields, List<double> defaults) {
  final parsed = [for (final field in fields) parseOptionalNumber(field)];
  if (parsed.every((value) => value == null)) return [];
  if (defaults.isEmpty) {
    return [for (final value in parsed) if (value != null) value];
  }
  return [
    for (var index = 0; index < parsed.length; index++)
      parsed[index] ??
          (index < defaults.length ? defaults[index] : defaults.last),
  ];
}

List<double> encodeSpacing(String text) {
  final value = parseOptionalNumber(text);
  if (value == null) return [];
  return [value];
}

/// そのステージの入力欄を自動（null）に戻す。
void resetStageInputs(OpticalSpec spec, String stageName) {
  final stage = spec.stageNamed(stageName);
  if (stage == null) return;
  stage.pattern = '並列';
  stage.params = [];
  stage.views = ['front'];
  stage.workWidthMm = null;
  stage.lightXyOrigin = opticalLightXyWork;
  for (final camera in spec.camerasOf(stageName)) {
    camera.tiltDeg = null;
    camera.wdMm = null;
    camera.offsetXMm = null;
    camera.orientation = 0;
  }
  for (final light in spec.lightsOf(stageName)) {
    light.distanceMm = null;
    light.angleDeg = null;
    light.xMm = null;
    light.yMm = null;
    light.topAngleDeg = null;
  }
}

bool isInterferenceNote(String note) => note.contains('干渉の可能性');

Map<String, dynamic> decodeCommandJson(String stdout) {
  final text = stdout.trim();
  if (text.isEmpty) {
    throw const FormatException('empty');
  }
  final decoded = jsonDecode(text);
  if (decoded is! Map) {
    throw const FormatException('not-object');
  }
  return Map<String, dynamic>.from(decoded);
}

List<FilledLayoutSlide> decodeFilledSlides(String stdout) {
  final json = decodeCommandJson(stdout);
  return _asMapList(json['filled']).map(FilledLayoutSlide.fromJson).toList();
}

List<String> commandNotes(String stderr) {
  return [
    for (final line in stderr.split(RegExp(r'\r?\n')))
      if (line.trim().isNotEmpty) line.trim(),
  ];
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

double? _focusComponent(Object? value, int index) {
  if (value is! List || index >= value.length) return null;
  return _asDouble(value[index]);
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

String? _asString(Object? value) {
  if (value == null) return null;
  final text = value.toString().trim();
  if (text.isEmpty) return null;
  return text;
}

List<String> _asStringList(Object? value) {
  if (value is! List) return [];
  return [
    for (final item in value)
      if (item != null && item.toString().trim().isNotEmpty)
        item.toString().trim(),
  ];
}

List<double> _asDoubleList(Object? value) {
  if (value is! List) return [];
  return [
    for (final item in value)
      if (_asDouble(item) != null) _asDouble(item)!,
  ];
}

List<Map<String, dynamic>> _asMapList(Object? value) {
  if (value is! List) return [];
  return [
    for (final item in value)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}

Map<String, String> _asStringMap(Object? value) {
  if (value is! Map) return {};
  return {
    for (final entry in value.entries)
      if (entry.key != null && entry.value != null)
        entry.key.toString(): entry.value.toString(),
  };
}
