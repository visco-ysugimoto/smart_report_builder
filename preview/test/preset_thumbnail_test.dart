import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/widgets/preset_thumbnail.dart';

void main() {
  test('overall-zoom schematic has two frames like pick-layout roles', () {
    final cells = presetSchematicCells('overall-zoom');
    expect(cells, hasLength(2));
    // 左が全体、右が拡大 1 枚（誤って右に 2 段描かない）。
    expect(cells[0].left, lessThan(cells[1].left));
    expect(cells[0].width, greaterThan(cells[1].width));
  });

  test('horizontal-2 and grid-2x2 keep expected frame counts', () {
    expect(presetSchematicCells('horizontal-2'), hasLength(2));
    expect(presetSchematicCells('grid-2x2'), hasLength(4));
  });

  testWidgets('PresetThumbnail paints without overflow', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: PresetThumbnail(
              key: Key('thumb-overall-zoom'),
              presetId: 'overall-zoom',
              size: 44,
              selected: true,
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('thumb-overall-zoom')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
