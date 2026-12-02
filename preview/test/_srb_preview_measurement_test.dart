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

final _zipPreviewFutures = <(ZipCatalog, String, int), Future<Uint8List>>{};
Future<void> _zipPreviewQueue = Future.value();

Future<Uint8List> _zipPreviewBytes(ZipCatalog catalog, String entry, int size) {
  final key = (catalog, entry, size);
  final existing = _zipPreviewFutures[key];
  if (existing != null) return existing;
  if (_zipPreviewFutures.length >= 48) {
    _zipPreviewFutures.remove(_zipPreviewFutures.keys.first);
  }
  final future = _zipPreviewQueue.then((_) async {
    if (!_zipPreviewFutures.containsKey(key)) throw StateError('Preview evicted');
    final bytes = await extractZipImage(catalog, entry);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (width, height) {
      if (width <= size && height <= size) return const ui.TargetImageSize();
      return width >= height ? ui.TargetImageSize(width: size) : ui.TargetImageSize(height: size);
    });
    try {
      final frame = await codec.getNextFrame();
      try {
        final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) throw const FormatException('Invalid image');
        return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  });
  _zipPreviewFutures[key] = future;
  _zipPreviewQueue = future.then<void>((_) {}, onError: (Object _, StackTrace stack) {});
  return future;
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
