import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';
final Map<String, Future<Uint8List>> _baselineFutures = {};

Future<Uint8List> _baselineBytes(ZipCatalog catalog, String entry) {
  final key = '${catalog.filePath}::$entry';
  final existing = _baselineFutures[key];
  if (existing != null) return existing;
  if (_baselineFutures.length >= 48) {
    _baselineFutures.remove(_baselineFutures.keys.first);
  }
  final future = Future(() => readZipEntryBytes(catalog, entry));
  _baselineFutures[key] = future;
  return future;
}

Future<Uint8List> _zipPreviewBytes(ZipCatalog catalog, String entry, int size) {
  return zipThumbnailPng(catalog: catalog, name: entry, size: size);
}


void main() {
  testWidgets('BMP thumbnail measurement', (tester) async {
    await tester.runAsync(() async {
      final catalog = readZipCatalog('test/_srb_preview_measurement.zip');
      final current = Platform.environment['SRB_MEASURE'] == 'new';
      final keys = catalog.byName.keys.toList();
      final watch = Stopwatch()..start();
      final startRss = ProcessInfo.currentRss;
      var peak = startRss, previous = 0, gap = 0;
      void sample() {
        final now = watch.elapsedMilliseconds;
        if (now - previous > gap) gap = now - previous;
        previous = now;
        if (ProcessInfo.currentRss > peak) peak = ProcessInfo.currentRss;
      }
      final ticker = Timer.periodic(const Duration(milliseconds: 8), (_) => sample());
      Future<void> display(String entry) async {
        final bytes = await (current ? _zipPreviewBytes(catalog, entry, 96) : _baselineBytes(catalog, entry));
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 96, targetHeight: 72);
        final frame = await codec.getNextFrame();
        frame.image.dispose();
        codec.dispose();
        sample();
      }
      await display(keys.first);
      final first = watch.elapsedMilliseconds;
      await Future.wait(keys.skip(1).map(display));
      ticker.cancel();
      print('MEASURE current=$current firstMs=$first allMs=${watch.elapsedMilliseconds} maxGapMs=$gap peakRssDeltaMiB=${((peak-startRss)/1048576).toStringAsFixed(1)}');
    });
  });
}
