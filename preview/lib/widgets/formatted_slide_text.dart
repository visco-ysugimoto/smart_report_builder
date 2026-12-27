import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Python が確定した書式と改行を、そのままスライドへ描く。
class FormattedSlideText extends StatelessWidget {
  const FormattedSlideText({
    super.key,
    required this.format,
    required this.scale,
  });

  final Map<String, dynamic> format;
  final double scale;

  static Color colorOf(Object? value) {
    final raw = value?.toString() ?? '';
    if (raw.length == 7 && raw.startsWith('#')) {
      final rgb = int.tryParse(raw.substring(1), radix: 16);
      if (rgb != null) return Color(0xFF000000 | rgb);
    }
    return const Color(0xFF000000);
  }

  @override
  Widget build(BuildContext context) {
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
      color: colorOf(format['color']),
      letterSpacing: 0,
      wordSpacing: 0,
      height: 1.0,
      leadingDistribution: TextLeadingDistribution.even,
    );
    final paragraphs = [
      for (final p in (format['paragraphs'] as List? ?? const []))
        [for (final line in p as List) line.toString()],
    ];

    Widget lineWidget(String line, bool justify) {
      final visible = line.trimRight();
      if (justify && visible.characters.length > 1) {
        return SizedBox(
          height: lineHeight,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final char in visible.characters)
                Text(
                  char,
                  style: style,
                  softWrap: false,
                  textScaler: TextScaler.noScaling,
                ),
            ],
          ),
        );
      }
      final alignment = switch (align) {
        'center' => Alignment.center,
        'right' => Alignment.centerRight,
        _ => Alignment.centerLeft,
      };
      return SizedBox(
        height: lineHeight,
        child: OverflowBox(
          alignment: alignment,
          minWidth: 0,
          maxWidth: double.infinity,
          minHeight: 0,
          maxHeight: double.infinity,
          child: Text(
            line.isEmpty ? ' ' : visible,
            style: style,
            softWrap: false,
            maxLines: 1,
            overflow: TextOverflow.visible,
            textScaler: TextScaler.noScaling,
          ),
        ),
      );
    }

    final lines = <Widget>[
      for (final paragraph in paragraphs)
        for (var i = 0; i < paragraph.length; i++)
          lineWidget(
            paragraph[i],
            align == 'justify' && i < paragraph.length - 1,
          ),
    ];
    final anchor = switch (format['anchor']) {
      'middle' => Alignment.center,
      'bottom' => Alignment.bottomCenter,
      _ => Alignment.topCenter,
    };
    final total = lines.length * lineHeight;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(
          0.0,
          constraints.maxWidth - padding[0] - padding[2],
        );
        final height = math.max(
          0.0,
          constraints.maxHeight - padding[1] - padding[3],
        );
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: padding[0],
              top: padding[1],
              width: width,
              height: height,
              child: OverflowBox(
                alignment: anchor,
                minWidth: width,
                maxWidth: width,
                minHeight: 0,
                maxHeight: double.infinity,
                child: SizedBox(
                  width: width,
                  height: total,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: lines,
                  ),
                ),
              ),
            ),
            if (format['overflow'] == true)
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
          ],
        );
      },
    );
  }
}
