import 'package:flutter/material.dart';

/// プリセット模式図の枠（0〜1）。Python の pick-layout roles 数と揃える。
List<Rect> presetSchematicCells(String presetId) {
  Rect c(double l, double t, double w, double h) => Rect.fromLTWH(l, t, w, h);
  switch (presetId) {
    case 'horizontal-1':
      return [c(0, 0, 1, 1)];
    case 'horizontal-2':
      return [c(0, 0, 0.5, 1), c(0.5, 0, 0.5, 1)];
    case 'horizontal-3':
      return [c(0, 0, 1 / 3, 1), c(1 / 3, 0, 1 / 3, 1), c(2 / 3, 0, 1 / 3, 1)];
    case 'horizontal-4':
      return [
        c(0, 0, 0.25, 1),
        c(0.25, 0, 0.25, 1),
        c(0.5, 0, 0.25, 1),
        c(0.75, 0, 0.25, 1),
      ];
    case 'vertical-2':
      return [c(0, 0, 1, 0.5), c(0, 0.5, 1, 0.5)];
    case 'vertical-3':
      return [c(0, 0, 1, 1 / 3), c(0, 1 / 3, 1, 1 / 3), c(0, 2 / 3, 1, 1 / 3)];
    case 'grid-2x2':
      return [
        c(0, 0, 0.5, 0.5),
        c(0.5, 0, 0.5, 0.5),
        c(0, 0.5, 0.5, 0.5),
        c(0.5, 0.5, 0.5, 0.5),
      ];
    case 'grid-2x3':
      return [
        for (var row = 0; row < 2; row++)
          for (var col = 0; col < 3; col++)
            c(col / 3, row / 2, 1 / 3, 0.5),
      ];
    case 'grid-3x2':
      return [
        for (var row = 0; row < 3; row++)
          for (var col = 0; col < 2; col++)
            c(col / 2, row / 3, 0.5, 1 / 3),
      ];
    case 'grid-3x3':
      return [
        for (var row = 0; row < 3; row++)
          for (var col = 0; col < 3; col++)
            c(col / 3, row / 3, 1 / 3, 1 / 3),
      ];
    case 'overall-zoom':
      // pick-layout: roles=["image","zoom"]（左に全体、右に拡大 1 枚）。
      return [c(0, 0, 0.62, 1), c(0.66, 0.12, 0.34, 0.76)];
    default:
      return [c(0, 0, 1, 1)];
  }
}

/// レイアウト型の模式図。LayoutResult は使わず固定の枠配置だけ描く。
class PresetThumbnail extends StatelessWidget {
  const PresetThumbnail({
    super.key,
    required this.presetId,
    this.size = 28,
    this.selected = false,
  });

  final String presetId;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size * 1.35,
      height: size,
      child: CustomPaint(
        painter: _PresetSchematicPainter(
          presetId: presetId,
          fill: selected ? scheme.primary : scheme.surfaceContainerHighest,
          stroke: selected ? scheme.primary : scheme.outlineVariant,
        ),
      ),
    );
  }
}

class _PresetSchematicPainter extends CustomPainter {
  _PresetSchematicPainter({
    required this.presetId,
    required this.fill,
    required this.stroke,
  });

  final String presetId;
  final Color fill;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..color = fill.withValues(alpha: 0.55);
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = stroke;
    final rects = presetSchematicCells(presetId);
    final pad = 1.0;
    final inner = Rect.fromLTWH(pad, pad, size.width - pad * 2, size.height - pad * 2);
    for (final cell in rects) {
      final r = Rect.fromLTWH(
        inner.left + inner.width * cell.left,
        inner.top + inner.height * cell.top,
        inner.width * cell.width,
        inner.height * cell.height,
      ).deflate(0.5);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(1.5)), paint);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(1.5)), border);
    }
  }

  @override
  bool shouldRepaint(covariant _PresetSchematicPainter oldDelegate) {
    return oldDelegate.presetId != presetId ||
        oldDelegate.fill != fill ||
        oldDelegate.stroke != stroke;
  }
}