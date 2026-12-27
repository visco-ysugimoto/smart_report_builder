import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/app_settings.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/optical_layout.dart';
import 'package:smart_report_preview/screens/camera_layout_screen.dart';
import 'package:smart_report_preview/theme/app_theme.dart';

void main() {
  test('moves a root optical_layout.json into .smart-report', () async {
    final root = await Directory.systemTemp.createTemp('optical-spec-');
    addTearDown(() => root.delete(recursive: true));
    final legacy = File(
      '${root.path}${Platform.pathSeparator}$opticalLayoutFileName',
    );
    await legacy.writeAsString(
      '{"schema_version":1,"stages":[],"cameras":[],"lights":[]}',
    );

    final path = await resolveOpticalLayoutSpecPath(root.path);
    expect(path, opticalLayoutSpecPath(root.path));
    expect(await File(path).exists(), isTrue);
    expect(await legacy.exists(), isFalse);
    expect(
      path.contains('$smartReportWorkspaceName${Platform.pathSeparator}'),
      isTrue,
    );
  });

  test('keeps the workspace copy and deletes a leftover root file', () async {
    final root = await Directory.systemTemp.createTemp('optical-spec-both-');
    addTearDown(() => root.delete(recursive: true));
    final preferred = File(opticalLayoutSpecPath(root.path));
    await preferred.parent.create(recursive: true);
    await preferred.writeAsString(
      '{"schema_version":1,"stages":[],"cameras":[],"lights":[],"kept":true}',
    );
    final legacy = File(legacyOpticalLayoutSpecPath(root.path));
    await legacy.writeAsString(
      '{"schema_version":1,"stages":[],"cameras":[],"lights":[],"kept":false}',
    );

    final path = await resolveOpticalLayoutSpecPath(root.path);
    expect(path, preferred.path);
    expect(await legacy.exists(), isFalse);
    expect(await File(path).readAsString(), contains('"kept":true'));
  });

  test('validates optical input before applying automatic defaults', () {
    expect(invalidOpticalNumber(''), isFalse);
    expect(parseOptionalNumber('１５０'), 150);
    expect(invalidOpticalNumber('15O'), isTrue);
    expect(invalidOpticalNumber('NaN'), isTrue);
    expect(invalidOpticalNumber('Infinity'), isTrue);
  });

  test('equipment reload preserves distances on the matching camera only', () {
    OpticalCamera camera(String id, {double? distance}) => OpticalCamera(
      id: id,
      stage: 'stage',
      cameraModel: 'Model',
      lensModel: 'Lens',
      wdMm: distance,
    );
    final saved = OpticalSpec(cameras: [camera('C1', distance: 150)]);
    final incoming = OpticalSpec(cameras: [camera('C1'), camera('C2')]);
    final merged = saved.withEquipment(incoming);
    expect(merged.cameras.map((item) => item.wdMm), [150, null]);
    expect(
      merged.equipmentLabels.difference(saved.equipmentLabels),
      hasLength(1),
    );
  });

  test('appearance colors stay on the spec and survive equipment reload', () {
    final spec = _sampleSpec();
    spec.cameras.first.wdMm = 120;
    spec.applyAppearance({
      'dim_color': '#000000',
      'axis_color': '#FF0000',
      'light_label_color': '#2F6BFF',
    });
    expect(spec.toJson()['appearance'], {
      'dim_color': '#000000',
      'axis_color': '#FF0000',
      'light_label_color': '#2F6BFF',
    });
    expect(spec.cameras.first.wdMm, 120);

    final merged = spec.withEquipment(_sampleSpec());
    expect(merged.appearance['dim_color'], '#000000');
    expect(merged.cameras.first.wdMm, 120);
    merged.applyAppearance({
      'dim_color': '#112233',
      'axis_color': '#445566',
      'light_label_color': '#778899',
    });
    expect(merged.appearance['dim_color'], '#112233');
    expect(merged.cameras.first.wdMm, 120);
    expect(merged.cameras.first.cameraModel, 'VTC-D050M0A-SE');
  });

  test('blank fields stay null and full-width digits become numbers', () {
    expect(parseOptionalNumber(''), isNull);
    expect(parseOptionalNumber('  '), isNull);
    expect(parseOptionalNumber('１５２．６'), 152.6);
    expect(parseOptionalNumber('－９０'), -90);
    expect(formatOptionalNumber(152.6), '152.6');
    expect(formatOptionalNumber(-90), '-90');
  });

  test('opposed left-right defaults are -90 then +90', () {
    expect(defaultAngles('対向(左右)', 2), [-90, 90]);
    expect(encodeStageAngles(['', ''], defaultAngles('対向(左右)', 2)), isEmpty);
    expect(encodeStageAngles(['-80', ''], defaultAngles('対向(左右)', 2)), [
      -80,
      90,
    ]);
  });

  test('reset clears the stage inputs back to automatic', () {
    final spec = _sampleSpec();
    spec.stages.first.pattern = '対向(左右)';
    spec.stages.first.params = [-80, 90];
    spec.stages.first.views = ['front', 'top'];
    spec.stages.first.workWidthMm = 40;
    spec.stages.first.lightXyOrigin = opticalLightXyCamera;
    spec.cameras.first.wdMm = 80;
    spec.cameras.first.tiltDeg = 12;
    spec.lights.first.distanceMm = 10;
    spec.lights.first.xMm = 6;
    spec.lights.first.yMm = -14;
    spec.lights.first.topAngleDeg = 35;

    resetStageInputs(spec, 'ST1');

    final stage = spec.stages.first;
    expect(stage.pattern, '並列');
    expect(stage.params, isEmpty);
    expect(stage.views, ['front']);
    expect(stage.workWidthMm, isNull);
    expect(stage.lightXyOrigin, opticalLightXyWork);
    expect(spec.cameras.first.wdMm, isNull);
    expect(spec.cameras.first.tiltDeg, isNull);
    expect(spec.lights.first.distanceMm, isNull);
    expect(spec.lights.first.xMm, isNull);
    expect(spec.lights.first.yMm, isNull);
    expect(spec.lights.first.topAngleDeg, isNull);
    expect(spec.cameras.first.cameraModel, 'VTC-D050M0A-SE');
  });

  test('light xy round-trips and equipment reload keeps it', () {
    final spec = _sampleSpec();
    expect(spec.lights.first.xMm, isNull);
    expect(spec.lights.first.yMm, isNull);
    spec.lights.first.xMm = -8.5;
    spec.lights.first.yMm = 21;
    final again = OpticalSpec.fromJson(
      jsonDecode(spec.toJsonText()) as Map<String, dynamic>,
    );
    expect(again.lights.first.xMm, -8.5);
    expect(again.lights.first.yMm, 21);
    expect(again.lights.first.toJson()['x_mm'], -8.5);
    expect(again.lights.first.toJson()['y_mm'], 21);

    final missing = OpticalLight.fromJson({
      'id': 'L9',
      'stage': 'ST1',
      'model': 'M',
    });
    expect(missing.xMm, isNull);
    expect(missing.yMm, isNull);

    final reloaded = again.withEquipment(_sampleSpec());
    expect(reloaded.lights.first.xMm, -8.5);
    expect(reloaded.lights.first.yMm, 21);
  });

  test('top angle round-trips and stays separate from the side angle', () {
    final spec = _sampleSpec();
    expect(spec.lights.first.topAngleDeg, isNull);
    spec.lights.first.angleDeg = 12;
    spec.lights.first.topAngleDeg = -40;
    final again = OpticalSpec.fromJson(
      jsonDecode(spec.toJsonText()) as Map<String, dynamic>,
    );
    expect(again.lights.first.angleDeg, 12);
    expect(again.lights.first.topAngleDeg, -40);
    expect(again.lights.first.toJson()['top_angle_deg'], -40);

    final missing = OpticalLight.fromJson({
      'id': 'L9',
      'stage': 'ST1',
      'model': 'M',
    });
    expect(missing.topAngleDeg, isNull);

    final reloaded = again.withEquipment(_sampleSpec());
    expect(reloaded.lights.first.angleDeg, 12);
    expect(reloaded.lights.first.topAngleDeg, -40);
  });

  test('switching xy origin rebases entered values and leaves blanks', () {
    final light = OpticalLight(
      id: 'Cam1-4_L1',
      stage: 'ST2',
      model: 'LDL2-50x30BL2',
      base: 'Cam1-4',
      xMm: 10,
      yMm: -20,
    );
    rebaseLightXy(
      light: light,
      fromOrigin: opticalLightXyCamera,
      toOrigin: opticalLightXyWork,
      focusX: 53.5371,
      focusY: 0,
    );
    expect(light.xMm, closeTo(63.5371, 1e-6));
    expect(light.yMm, -20);
    expect(light.angleDeg, isNull);

    final blank = OpticalLight(
      id: 'Cam1-4_L2',
      stage: 'ST2',
      model: 'LDL2-50x30RD2',
      base: 'Cam1-4',
    );
    rebaseLightXy(
      light: blank,
      fromOrigin: opticalLightXyWork,
      toOrigin: opticalLightXyCamera,
      focusX: 53.5371,
      focusY: 0,
    );
    expect(blank.xMm, isNull);
    expect(blank.yMm, isNull);
  });

  test('missing light xy origin stays work center and round-trips', () {
    final missing = OpticalStage.fromJson({'name': 'ST1'});
    expect(missing.lightXyOrigin, opticalLightXyWork);
    final spec = _sampleSpec();
    spec.stages.first.lightXyOrigin = opticalLightXyCamera;
    final again = OpticalSpec.fromJson(
      jsonDecode(spec.toJsonText()) as Map<String, dynamic>,
    );
    expect(again.stages.first.lightXyOrigin, opticalLightXyCamera);
    expect(
      again.stages.first.toJson()['light_xy_origin'],
      opticalLightXyCamera,
    );
    final reloaded = again.withEquipment(_sampleSpec());
    expect(reloaded.stages.first.lightXyOrigin, opticalLightXyCamera);
  });

  test('json keeps nulls so the core can treat them as automatic', () {
    final spec = _sampleSpec();
    final again = OpticalSpec.fromJson(
      jsonDecode(spec.toJsonText()) as Map<String, dynamic>,
    );
    expect(again.stages.first.workWidthMm, isNull);
    expect(again.cameras.first.wdMm, isNull);
    expect(again.cameras.first.cableModel, isNull);
    expect(again.lights.first.kind, 'front');
    expect(again.toJson()['schema_version'], 1);
    expect(again.showLwd, isTrue);
    expect(again.showWd, isTrue);
    expect(again.toJson()['show_lwd'], isTrue);
    expect(again.toJson()['show_wd'], isTrue);
  });

  test('camera orientation and rear view round-trip through json', () {
    final spec = _sampleSpec();
    expect(spec.cameras.first.orientation, 0);
    expect(spec.cameras.first.toJson()['orientation'], 0);
    spec.cameras.first.orientation = 90;
    spec.stages.first.setView('rear', true);
    final again = OpticalSpec.fromJson(
      jsonDecode(spec.toJsonText()) as Map<String, dynamic>,
    );
    expect(again.cameras.first.orientation, 90);
    spec.cameras.first.orientation = 180;
    final flipped = OpticalSpec.fromJson(
      jsonDecode(spec.toJsonText()) as Map<String, dynamic>,
    );
    expect(flipped.cameras.first.orientation, 180);
    expect(flipped.cameras.first.toJson()['orientation'], 180);
    expect(again.stages.first.showsRear, isTrue);
    expect(again.stages.first.views, ['front', 'rear']);

    final reloaded = again.withEquipment(_sampleSpec());
    expect(reloaded.cameras.first.orientation, 90);
    final kept = flipped.withEquipment(_sampleSpec());
    expect(kept.cameras.first.orientation, 180);
    resetStageInputs(reloaded, 'ST1');
    expect(reloaded.cameras.first.orientation, 0);

    final odd = OpticalCamera.fromJson({
      'id': 'C9',
      'stage': 'ST1',
      'camera_model': 'M',
      'lens_model': 'L',
      'orientation': 45,
    });
    expect(odd.orientation, 0);
  });

  test('missing show_lwd and show_wd default to true for older specs', () {
    final again = OpticalSpec.fromJson({
      'schema_version': 1,
      'work_width_mm': 60,
      'stages': [],
      'cameras': [],
      'lights': [],
    });
    expect(again.showLwd, isTrue);
    expect(again.showWd, isTrue);

    final off = OpticalSpec.fromJson({
      'schema_version': 1,
      'work_width_mm': 60,
      'show_lwd': false,
      'show_wd': false,
      'stages': [],
      'cameras': [],
      'lights': [],
    });
    expect(off.showLwd, isFalse);
    expect(off.showWd, isFalse);
  });

  test('interference notes are the ones that mention a possible clash', () {
    expect(isInterferenceNote('Cam1: 干渉の可能性'), isTrue);
    expect(isInterferenceNote('配置: 並列'), isFalse);
  });

  test('preview json supplies the automatic WD and the slide result', () {
    final preview = StagePreview.fromJson({
      'notes': ['Cam1-1 と照明が干渉の可能性'],
      'cameras': [
        {
          'id': 'Cam1-1',
          'tilt_deg': 0,
          'wd_mm': 152.6,
          'wd_source': 'レンズ図',
          'offset_x_mm': 0,
          'focus': [0, 0],
        },
      ],
      'lights': [
        {
          'id': 'Cam1-1_L1',
          'distance_mm': 20,
          'lwd_mm': 20,
          'lwd_source': '既定:同軸',
          'angle_deg': 0,
          'top_x_mm': 4.5,
          'top_y_mm': -18,
          'top_angle_deg': 0,
        },
      ],
    });
    expect(preview.cameras['Cam1-1']?.wdMm, 152.6);
    expect(preview.cameras['Cam1-1']?.focusXMm, 0);
    expect(preview.cameras['Cam1-1']?.wdSource, 'レンズ図');
    expect(preview.lights['Cam1-1_L1']?.distanceMm, 20);
    expect(preview.lights['Cam1-1_L1']?.lwdMm, 20);
    expect(preview.lights['Cam1-1_L1']?.lwdSource, '既定:同軸');
    expect(preview.lights['Cam1-1_L1']?.resolvedLwdMm, 20);
    expect(preview.lights['Cam1-1_L1']?.topXMm, 4.5);
    expect(preview.lights['Cam1-1_L1']?.topYMm, -18);
    expect(preview.lights['Cam1-1_L1']?.topAngleDeg, 0);
    expect(preview.notes.single, contains('干渉の可能性'));

    final filled = decodeFilledSlides(
      jsonEncode({
        'filled': [
          {
            'stage': 'ST1',
            'slide': 'Slide_CAM_Layout1',
            'index': 7,
            'scale': 0.8,
            'created': false,
            'notes': [],
          },
        ],
      }),
    );
    expect(filled.single.index, 7);
    expect(filled.single.slide, 'Slide_CAM_Layout1');
    expect(filled.single.created, isFalse);
  });

  testWidgets('shows the stage, the camera, and the write button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CameraLayoutScreen(
          reportDirectory: r'C:\case\評価',
          reportPath: r'C:\case\評価\report.pptx',
          xlsmPath: r'C:\case\評価\list.xlsm',
          svgRoot: r'C:\svg_cache',
          pythonExecutable: 'python',
          initialSpec: _sampleSpec(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ST1'), findsWidgets);
    expect(find.textContaining('VTC-D050M0A-SE'), findsOneWidget);
    expect(find.textContaining('MGTL0345VM'), findsOneWidget);
    expect(find.text('表記ゆれ'), findsOneWidget);
    expect(find.text('LWD mm'), findsOneWidget);
    expect(find.text('X mm'), findsOneWidget);
    expect(find.text('Y mm'), findsOneWidget);
    expect(find.text('上面θ°'), findsOneWidget);
    expect(find.text('側面角度°'), findsOneWidget);
    expect(find.text('取り付け・側面図'), findsOneWidget);
    expect(find.text('上面図'), findsOneWidget);
    expect(find.byKey(const Key('layout-light-xy-origin')), findsOneWidget);
    expect(find.text('照明全体のXY基準'), findsOneWidget);
    expect(find.text('LWD を表示'), findsOneWidget);
    expect(find.text('WD を表示'), findsOneWidget);
    expect(find.byKey(const Key('layout-pattern')), findsOneWidget);
    expect(find.byKey(const Key('layout-show-lwd')), findsOneWidget);
    expect(find.byKey(const Key('layout-show-wd')), findsOneWidget);
    expect(find.byKey(const Key('layout-view-rear')), findsOneWidget);
    expect(find.byKey(const Key('layout-orientation-Cam1-1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('layout-orientation-Cam1-1')));
    await tester.pumpAndSettle();
    expect(find.text('180°'), findsWidgets);
    await tester.tap(find.text('180°').last);
    await tester.pumpAndSettle();
    expect(find.text('180°'), findsOneWidget);
    expect(find.byKey(const Key('layout-write')), findsOneWidget);
  });

  testWidgets('narrow pane keeps camera and light fields without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CameraLayoutScreen(
          reportDirectory: r'C:\case\評価',
          reportPath: r'C:\case\評価\report.pptx',
          xlsmPath: r'C:\case\評価\list.xlsm',
          svgRoot: r'C:\svg_cache',
          pythonExecutable: 'python',
          initialSpec: _sampleSpec(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('layout-orientation-Cam1-1')), findsOneWidget);
    expect(find.text('上面θ°'), findsOneWidget);
    expect(find.text('位置・向き'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [
    Size(1920, 1200),
    Size(1440, 900),
    Size(1280, 800),
  ]) {
    testWidgets('camera and light fields share rows at ${size.width.toInt()}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CameraLayoutScreen(
            reportDirectory: r'C:\case\評価',
            reportPath: r'C:\case\評価\report.pptx',
            xlsmPath: r'C:\case\評価\list.xlsm',
            svgRoot: r'C:\svg_cache',
            pythonExecutable: 'python',
            initialSpec: _sampleSpec(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder field(String label) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      Finder dropdown(String prefix) => find.byWidgetPredicate((w) {
        final key = w.key;
        return key is ValueKey<String> &&
            key.value.startsWith(prefix) &&
            w is DropdownButtonFormField;
      });

      void sameRow(List<Finder> fields) {
        final rects = [for (final f in fields) tester.getRect(f)];
        for (var i = 0; i < rects.length; i++) {
          expect(rects[i].top, closeTo(rects.first.top, 1), reason: '$rects');
          expect(rects[i].width, greaterThanOrEqualTo(88));
          if (i > 0) {
            expect(rects[i].left, greaterThanOrEqualTo(rects[i - 1].right));
          }
        }
      }

      final cameraFields = [
        field('角度°'),
        field('WD mm'),
        field('位置X mm'),
        find.byKey(const Key('layout-orientation-Cam1-1')),
      ];
      if (size.width >= 1440) {
        sameRow(cameraFields);
      } else {
        // テスト用の幅広い字形では、共通の列幅を保ったまま折り返す
        sameRow(cameraFields.take(3).toList());
      }
      final lightRow = [
        dropdown('layout-base-'),
        dropdown('layout-kind-'),
        field('LWD mm'),
        field('側面角度°'),
      ];
      if (size.width >= 1440) {
        sameRow(lightRow);
      } else {
        // テスト用の幅広い字形では読めなくなる前に折り返す
        sameRow(lightRow.take(3).toList());
      }
      final topRow = [field('X mm'), field('Y mm'), field('上面θ°')];
      sameRow(topRow);

      final cameraRow = [
        field('角度°'),
        field('WD mm'),
        field('位置X mm'),
        find.byKey(const Key('layout-orientation-Cam1-1')),
      ];
      void aligned(List<Finder> row) {
        for (var i = 0; i < row.length; i++) {
          final expected = tester.getRect(cameraRow[i]);
          final actual = tester.getRect(row[i]);
          expect(actual.left, closeTo(expected.left, 0.5));
          expect(actual.width, closeTo(expected.width, 0.5));
        }
      }

      aligned(topRow);
      if (size.width >= 1440) {
        aligned(lightRow);
      } else {
        for (final f in [...cameraFields, ...lightRow]) {
          expect(tester.getRect(f).width, closeTo(156, 0.5));
        }
      }
      if (size.width == 1920) {
        for (final f in [...cameraRow, ...lightRow, ...topRow]) {
          expect(tester.getRect(f).width, closeTo(156, 0.5));
        }
      }

      // 空欄の数値入力でも、欄の中のラベルが省略されない
      for (final element in find.byType(TextField).evaluate()) {
        final widget = element.widget as TextField;
        final label = widget.decoration?.labelText;
        if (label == null) continue;
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: Theme.of(element).textTheme.bodyLarge,
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final width = (element.renderObject! as RenderBox).size.width;
        expect(width, greaterThanOrEqualTo(painter.width + 24), reason: label);
        painter.dispose();
      }
      expect(
        tester.getRect(field('X mm')).top,
        greaterThan(tester.getRect(field('LWD mm')).bottom),
      );

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('saved layout colors reach preview, write, and reload', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final created = await tester.runAsync(
      () => Directory.systemTemp.createTemp('layout-colors-'),
    );
    final root = created!;
    addTearDown(() => root.delete(recursive: true));
    final settings = AppSettings(
      file: File('${root.path}${Platform.pathSeparator}settings.json'),
    );
    await tester.runAsync(() {
      return settings.save(
        const ReportDefaults(
          dimColor: '#C000C0',
          axisColor: '#0070C0',
          lightLabelColor: '#008000',
        ),
      );
    });

    final spec = _sampleSpec()
      ..cameras.first.wdMm = 88
      ..applyAppearance({
        'dim_color': '#C000C0',
        'axis_color': '#0070C0',
        'light_label_color': '#008000',
      });
    final previewSpecs = <Map<String, dynamic>>[];
    final filledSpecs = <Map<String, dynamic>>[];
    Future<OpticalCommandResult> run(List<String> args) async {
      if (args.first == 'layout-preview') {
        final specPath = args[args.indexOf('--spec') + 1];
        final decoded = jsonDecode(await File(specPath).readAsString());
        previewSpecs.add(Map<String, dynamic>.from(decoded as Map));
        return const OpticalCommandResult(
          0,
          '{"cameras":[],"lights":[],"notes":[]}',
          '',
        );
      }
      if (args.first == 'layout-spec') {
        final out = args[args.indexOf('--out') + 1];
        await File(out).writeAsString(_sampleSpec().toJsonText());
        return const OpticalCommandResult(0, '', '');
      }
      if (args.first == 'fill-layout') {
        final specPath = args[args.indexOf('--spec') + 1];
        filledSpecs.add(
          Map<String, dynamic>.from(
            jsonDecode(await File(specPath).readAsString()) as Map,
          ),
        );
        return const OpticalCommandResult(0, '{"filled":[]}', '');
      }
      return OpticalCommandResult(1, '', 'unexpected ${args.first}');
    }

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CameraLayoutScreen(
          reportDirectory: root.path,
          reportPath: '${root.path}${Platform.pathSeparator}report.pptx',
          xlsmPath: '${root.path}${Platform.pathSeparator}list.xlsm',
          svgRoot: '${root.path}${Platform.pathSeparator}svg',
          pythonExecutable: 'python',
          run: run,
          initialSpec: spec,
          settings: settings,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() {
      return settings.save(
        const ReportDefaults(
          dimColor: '#000000',
          axisColor: '#FF0000',
          lightLabelColor: '#2F6BFF',
        ),
      );
    });
    await _pumpUntil(tester, () => previewSpecs.isNotEmpty, root: root);

    expect(previewSpecs.last['appearance'], {
      'dim_color': '#000000',
      'axis_color': '#FF0000',
      'light_label_color': '#2F6BFF',
    });
    expect(previewSpecs.last['cameras'][0]['wd_mm'], 88);

    final previewCount = previewSpecs.length;
    await tester.tap(find.byTooltip('再読み込み'));
    await _pumpUntil(
      tester,
      () => find.widgetWithText(FilledButton, '再読み込み').evaluate().isNotEmpty,
    );
    await tester.tap(find.widgetWithText(FilledButton, '再読み込み'));
    await _pumpUntil(tester, () => previewSpecs.length > previewCount);

    final reloaded = await tester.runAsync(() async {
      return jsonDecode(
            await File(opticalLayoutSpecPath(root.path)).readAsString(),
          )
          as Map<String, dynamic>;
    });
    expect(reloaded!['appearance']['dim_color'], '#000000');
    expect(reloaded['appearance']['axis_color'], '#FF0000');
    expect(reloaded['cameras'][0]['wd_mm'], 88);
    expect(previewSpecs.last['appearance']['dim_color'], '#000000');

    await _pumpUntil(tester, () {
      final button = tester.widget<FilledButton>(
        find.byKey(const Key('layout-write')),
      );
      return button.onPressed != null;
    });
    await tester.tap(find.byKey(const Key('layout-write')));
    await _pumpUntil(tester, () => filledSpecs.isNotEmpty);
    expect(filledSpecs, isNotEmpty);
    expect(filledSpecs.last['appearance'], {
      'dim_color': '#000000',
      'axis_color': '#FF0000',
      'light_label_color': '#2F6BFF',
    });
    expect(filledSpecs.last['cameras'][0]['wd_mm'], 88);
  });
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  Directory? root,
}) async {
  for (var i = 0; i < 80; i++) {
    if (done()) {
      await tester.pump();
      return;
    }
    await tester.runAsync(() {
      return Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
  }
  final specFile = root == null ? null : File(opticalLayoutSpecPath(root.path));
  final saved = specFile != null && specFile.existsSync()
      ? specFile.readAsStringSync()
      : '(仕様ファイルなし)';
  final texts = tester
      .widgetList<Text>(find.byType(Text))
      .map((widget) => widget.data)
      .whereType<String>()
      .take(12)
      .join(' | ');
  fail('画面の更新が終わりませんでした\n$saved\n$texts');
}

OpticalSpec _sampleSpec() {
  return OpticalSpec(
    stages: [OpticalStage(name: 'ST1')],
    cameras: [
      OpticalCamera(
        id: 'Cam1-1',
        stage: 'ST1',
        cameraModel: 'VTC-D050M0A-SE',
        lensModel: 'MGTL0345VM',
        wdCatalogMm: 111,
        flags: ['表記ゆれ'],
      ),
    ],
    lights: [
      OpticalLight(
        id: 'Cam1-1_L1',
        stage: 'ST1',
        model: 'IFVA-50WHV',
        base: 'Cam1-1',
        kind: 'coaxial',
      ),
    ],
  );
}
