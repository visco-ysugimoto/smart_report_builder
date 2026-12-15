import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/svg_list_update.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parses check-only JSON from stdout with trailing log noise', () {
    const payload = {
      'ok': true,
      'added': ['cam_svg/a_1.svg'],
      'changed': ['lens_svg/b_1.svg'],
      'removed': ['led_svg/c_1.svg'],
      'remote_count': 2,
      'local_count': 2,
      'has_updates': true,
    };
    final text = 'noise\n${jsonEncode(payload)}\n';
    final diff = SvgListDiff.tryParse(text);
    expect(diff, isNotNull);
    expect(diff!.ok, isTrue);
    expect(diff.hasUpdates, isTrue);
    expect(diff.added, ['cam_svg/a_1.svg']);
    expect(diff.changed, ['lens_svg/b_1.svg']);
    expect(diff.removed, ['led_svg/c_1.svg']);
  });

  test('treats auth failure payload as not ok', () {
    final diff = SvgListDiff.fromJson({
      'ok': false,
      'error': 'auth_or_connect',
      'message': 'connect_failed',
      'added': <String>[],
      'changed': <String>[],
      'removed': <String>[],
      'remote_count': 0,
      'local_count': 0,
      'has_updates': false,
    });
    expect(diff.ok, isFalse);
    expect(diff.hasUpdates, isFalse);
  });

  test('treats empty or failed SharePoint fetch as not ok without removals', () {
    final empty = SvgListDiff.fromJson({
      'ok': false,
      'error': 'empty_or_fetch_failed',
      'message': 'SharePoint list fetch failed or returned empty',
      'added': <String>[],
      'changed': <String>[],
      'removed': <String>[],
      'remote_count': 0,
      'local_count': 12,
      'has_updates': false,
    });
    expect(empty.ok, isFalse);
    expect(empty.removed, isEmpty);
    expect(empty.hasUpdates, isFalse);

    final failed = SvgListDiff.fromJson({
      'ok': false,
      'error': 'list_fetch_failed',
      'added': <String>[],
      'changed': <String>[],
      'removed': <String>['cam_svg/should_not_apply.svg'],
      'remote_count': 0,
      'local_count': 3,
      'has_updates': false,
    });
    expect(failed.ok, isFalse);
    // 失敗ペイロードの removed は同期適用に使わない（ok=false）
    expect(SvgListDiff.tryParse(jsonEncode({
      'ok': false,
      'error': 'empty_or_fetch_failed',
      'removed': ['cam_svg/a.svg'],
      'added': <String>[],
      'changed': <String>[],
      'remote_count': 0,
      'local_count': 1,
      'has_updates': false,
    }))!.ok, isFalse);
  });

  test('seeds bundled assets only when the cache folder has no svg', () async {
    final root = await Directory.systemTemp.createTemp('bundled-svg-seed');
    addTearDown(() => root.delete(recursive: true));
    final empty = Directory('${root.path}/empty')..createSync();
    final filled = Directory('${root.path}/filled')..createSync(recursive: true);
    File('${filled.path}/cam_svg/x_1.svg')
      ..createSync(recursive: true)
      ..writeAsStringSync('<svg/>');

    final bundle = _FakeAssetBundle({
      'assets/bundled_svg_cache/cam_svg/seed_1.svg': '<svg id="seed"/>',
      'assets/bundled_svg_cache/README.md': '# skip',
    });
    const keys = [
      'assets/bundled_svg_cache/cam_svg/seed_1.svg',
      'assets/bundled_svg_cache/README.md',
    ];

    expect(
      await seedBundledSvgCacheIfEmpty(
        cacheDir: empty.path,
        bundle: bundle,
        assetKeys: keys,
      ),
      isTrue,
    );
    expect(
      File('${empty.path}/cam_svg/seed_1.svg').readAsStringSync(),
      '<svg id="seed"/>',
    );
    expect(
      await seedBundledSvgCacheIfEmpty(
        cacheDir: filled.path,
        bundle: bundle,
        assetKeys: keys,
      ),
      isFalse,
    );
    expect(File('${filled.path}/cam_svg/seed_1.svg').existsSync(), isFalse);
  });
}

class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this._files);

  final Map<String, String> _files;

  @override
  Future<ByteData> load(String key) async {
    final text = _files[key];
    if (text == null) throw FlutterError('Missing asset $key');
    final bytes = utf8.encode(text);
    return ByteData.view(Uint8List.fromList(bytes).buffer);
  }
}
