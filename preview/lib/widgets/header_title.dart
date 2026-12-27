import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'formatted_slide_text.dart';

/// ヘッダーの高さ全体を使い、実際に見える文字を上下中央へ描く。
class HeaderTitle extends StatelessWidget {
  const HeaderTitle({super.key, required this.format, required this.scale});

  final Map<String, dynamic> format;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final header = format['previewHeader'] as Map;
    final ink = header['ink'] as List;
    final size = (format['fontPt'] as num? ?? 16).toDouble() * scale;
    final lineHeight =
        size * (format['lineSpacing'] as num? ?? 1.25).toDouble();
    final padding = [
      for (final value in (format['padding'] as List? ?? const [0, 0, 0, 0]))
        (value as num).toDouble() * scale,
    ];
    final align = format['align'] as String? ?? 'left';
    final style = TextStyle(
      inherit: false,
      fontFamily: format['font'] as String? ?? 'Yu Gothic',
      fontFamilyFallback: const ['Yu Gothic', 'Meiryo', 'MS Gothic'],
      fontSize: size,
      fontWeight: format['bold'] == true ? FontWeight.w700 : FontWeight.w400,
      color: FormattedSlideText.colorOf(format['color']),
      letterSpacing: 0,
      wordSpacing: 0,
      height: 1.0,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final lines = <String>[];
    final justified = <bool>[];
    for (final paragraph in (format['paragraphs'] as List? ?? const [])) {
      final list = paragraph as List;
      for (var i = 0; i < list.length; i++) {
        lines.add(list[i].toString().trimRight());
        justified.add(align == 'justify' && i < list.length - 1);
      }
    }

    double? top;
    double? bottom;
    for (var i = 0; i < lines.length && i < ink.length; i++) {
      final box = ink[i];
      if (box is! List || box.length != 2) continue;
      final a = i * lineHeight + (box[0] as num).toDouble() * size;
      final b = i * lineHeight + (box[1] as num).toDouble() * size;
      top = top == null ? a : math.min(top, a);
      bottom = bottom == null ? b : math.max(bottom, b);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(
          0.0,
          constraints.maxWidth - padding[0] - padding[2],
        );
        final height = constraints.maxHeight;
        final inkTop = top ?? 0;
        final inkBottom = bottom ?? 0;
        // 入りきらない長文は先頭から表示する。
        final start = inkBottom - inkTop <= height
            ? (height - (inkBottom - inkTop)) / 2 - inkTop
            : math.min(2 * scale, height / 4) - inkTop;

        final children = <Widget>[];
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].isEmpty ? ' ' : lines[i];
          final painter = TextPainter(
            text: TextSpan(text: line, style: style),
            textDirection: TextDirection.ltr,
            textScaler: TextScaler.noScaling,
            maxLines: 1,
          )..layout();
          final baseline = painter.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          );
          final textHeight = painter.height;
          painter.dispose();

          Widget child;
          if (justified[i] && line.characters.length > 1) {
            child = Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final char in line.characters)
                  Text(
                    char,
                    style: style,
                    softWrap: false,
                    textScaler: TextScaler.noScaling,
                  ),
              ],
            );
          } else {
            child = OverflowBox(
              alignment: switch (align) {
                'center' => Alignment.topCenter,
                'right' => Alignment.topRight,
                _ => Alignment.topLeft,
              },
              minWidth: 0,
              maxWidth: double.infinity,
              minHeight: 0,
              maxHeight: double.infinity,
              child: Text(
                line,
                style: style,
                softWrap: false,
                maxLines: 1,
                overflow: TextOverflow.visible,
                textScaler: TextScaler.noScaling,
              ),
            );
          }
          children.add(
            Positioned(
              left: padding[0],
              top: start + i * lineHeight - baseline,
              width: width,
              height: textHeight,
              child: child,
            ),
          );
        }
        if (format['overflow'] == true) {
          children.add(
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.fromBorderSide(
                      BorderSide(color: Color(0xFFE65100), width: 1),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return Stack(clipBehavior: Clip.hardEdge, children: children);
      },
    );
  }
}
