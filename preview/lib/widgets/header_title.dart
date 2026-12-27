import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'formatted_slide_text.dart';

/// テンプレートから継承したタイトルを、PPTX と同じ枠・位置・行間で描く。
/// 枠に収まらない文章も切り取らず、全文を表示する。
class HeaderTitle extends StatelessWidget {
  const HeaderTitle({super.key, required this.format, required this.scale});

  final Map<String, dynamic> format;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final meta = format['templateTitle'] as Map;
    final size = (format['fontPt'] as num? ?? 16).toDouble() * scale;
    final lineHeight = size * (format['lineSpacing'] as num? ?? 1.2).toDouble();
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(
          0.0,
          constraints.maxWidth - padding[0] - padding[2],
        );
        final available = constraints.maxHeight - padding[1] - padding[3];
        final total = lines.length * lineHeight;
        final start =
            padding[1] +
            switch (format['anchor']) {
              'middle' => (available - total) / 2,
              'bottom' => available - total,
              _ => 0.0,
            };
        final targetBaseline =
            (meta['baseline'] as num? ?? 0.92).toDouble() * size;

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
              top: start + i * lineHeight + targetBaseline - baseline,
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
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }
}
