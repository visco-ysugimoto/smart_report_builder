import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

AppLocalizations get _l => AppLocale.current;

/// `#RRGGBB` または `none` を Color に変換する。不正値は null。
Color? parseHexColor(String? value) {
  if (value == null || value.isEmpty || value.toLowerCase() == 'none') {
    return null;
  }
  final hex = value.startsWith('#') ? value.substring(1) : value;
  if (hex.length != 6) return null;
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return null;
  return Color(0xFF000000 | parsed);
}

String normalizeHexColor(String value, {required String fallback}) {
  if (value.toLowerCase() == 'none') return 'none';
  final hex = value.startsWith('#') ? value.substring(1) : value;
  if (hex.length != 6 || int.tryParse(hex, radix: 16) == null) {
    return fallback;
  }
  return '#${hex.toUpperCase()}';
}

String colorToHex(Color color) {
  final r = ((color.r * 255.0).round() & 0xFF)
      .toRadixString(16)
      .padLeft(2, '0');
  final g = ((color.g * 255.0).round() & 0xFF)
      .toRadixString(16)
      .padLeft(2, '0');
  final b = ((color.b * 255.0).round() & 0xFF)
      .toRadixString(16)
      .padLeft(2, '0');
  return '#$r$g$b'.toUpperCase();
}

/// 枠線・文字色のドロップダウン候補。
List<(String, String)> namedColorChoices({bool allowNone = false}) {
  return <(String, String)>[
    if (allowNone) ('none', _l.borderNone),
    ('#000000', _l.borderBlack),
    ('#666666', _l.borderGray),
    ('#FF0000', _l.borderRed),
    ('#2F6BFF', _l.borderBlue),
    ('#2E7D32', _l.borderGreen),
    ('#EF6C00', _l.borderOrange),
    ('#6A1B9A', _l.borderPurple),
  ];
}

/// 設定ダイアログのレイアウト色スウォッチ（既定色を含む）。
List<String> layoutColorSwatches({String? preferred}) {
  final colors = <String>{
    if (preferred != null && preferred.isNotEmpty) preferred.toUpperCase(),
    '#C000C0',
    '#0070C0',
    '#008000',
    for (final item in namedColorChoices()) item.$1.toUpperCase(),
  };
  return colors.toList();
}

/// 枠線・文字色・拡大枠色の共通ドロップダウン（色見本付き）。
class ColorChoiceField extends StatelessWidget {
  const ColorChoiceField({
    super.key,
    required this.fieldKey,
    required this.value,
    required this.onChanged,
    this.allowNone = false,
    this.fallback = '#000000',
  });

  final Key fieldKey;
  final String value;
  final ValueChanged<String> onChanged;
  final bool allowNone;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final choices = namedColorChoices(allowNone: allowNone);
    final normalized = normalizeHexColor(
      value,
      fallback: allowNone ? 'none' : fallback,
    );
    final selected = choices.any((item) => item.$1 == normalized)
        ? normalized
        : (allowNone ? 'none' : fallback);
    return DropdownButtonFormField<String>(
      key: fieldKey,
      initialValue: selected,
      isExpanded: true,
      isDense: true,
      decoration: const InputDecoration(isDense: true),
      items: [
        for (final item in choices)
          DropdownMenuItem(
            value: item.$1,
            child: Row(
              children: [
                if (item.$1 != 'none')
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: parseHexColor(item.$1),
                      border: Border.all(color: Colors.black26),
                    ),
                  )
                else
                  const SizedBox(width: 20),
                Flexible(child: Text(item.$2, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
      ],
      onChanged: (next) {
        if (next != null && next != selected) onChanged(next);
      },
    );
  }
}

/// 設定ダイアログ向け: 候補スウォッチ + カラーマップ。
class LayoutColorField extends StatelessWidget {
  const LayoutColorField({
    super.key,
    required this.label,
    required this.value,
    required this.defaultValue,
    required this.onChanged,
  });

  final String label;
  final String value;
  final String defaultValue;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final current = parseHexColor(value) ?? parseHexColor(defaultValue)!;
    final currentHex = colorToHex(current);
    final presets = layoutColorSwatches(preferred: defaultValue);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _ColorSwatch(color: current, size: 22, selected: true),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: theme.textTheme.labelLarge)),
              Text(
                currentHex,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamilyFallback: const [
                    'Consolas',
                    'Courier New',
                    'monospace',
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final hex in presets)
                _ColorSwatch(
                  color: parseHexColor(hex)!,
                  selected: currentHex == hex.toUpperCase(),
                  onTap: () => onChanged(hex.toUpperCase()),
                  tooltip: hex.toUpperCase(),
                ),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showColorMapPicker(
                    context,
                    initial: current,
                    title: label,
                  );
                  if (picked != null) onChanged(colorToHex(picked));
                },
                icon: const Icon(Icons.palette_outlined, size: 18),
                label: Text(l10n.settingsColorMap),
              ),
              TextButton(
                onPressed: () => onChanged(defaultValue.toUpperCase()),
                child: Text(l10n.settingsUseDefault),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<Color?> showColorMapPicker(
  BuildContext context, {
  required Color initial,
  String? title,
}) {
  return showDialog<Color>(
    context: context,
    builder: (dialogContext) => _ColorMapDialog(
      initial: initial,
      title: title ?? AppLocalizations.of(dialogContext).settingsColorMapTitle,
    ),
  );
}

class _ColorMapDialog extends StatefulWidget {
  const _ColorMapDialog({required this.initial, required this.title});

  final Color initial;
  final String title;

  @override
  State<_ColorMapDialog> createState() => _ColorMapDialogState();
}

class _ColorMapDialogState extends State<_ColorMapDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hex;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _hex = TextEditingController(text: colorToHex(widget.initial));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _setHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _hex.text = colorToHex(next.toColor());
    });
  }

  void _applyHex(String raw) {
    final parsed = parseHexColor(raw.trim());
    if (parsed == null) return;
    setState(() {
      _hsv = HSVColor.fromColor(parsed);
      _hex.text = colorToHex(parsed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final color = _hsv.toColor();
    final presets = layoutColorSwatches();

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final hex in presets)
                  _ColorSwatch(
                    color: parseHexColor(hex)!,
                    selected: colorToHex(color) == hex,
                    onTap: () => _applyHex(hex),
                    tooltip: hex,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 180,
              child: _SaturationValuePicker(hsv: _hsv, onChanged: _setHsv),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 28,
              child: _HueSlider(
                hue: _hsv.hue,
                onChanged: (hue) => _setHsv(_hsv.withHue(hue)),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _ColorSwatch(color: color, size: 28, selected: true),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _hex,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      hintText: '#RRGGBB',
                    ),
                    onSubmitted: _applyHex,
                    onEditingComplete: () => _applyHex(_hex.text),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            final parsed = parseHexColor(_hex.text.trim()) ?? color;
            Navigator.of(context).pop(parsed);
          },
          child: Text(l10n.ok),
        ),
      ],
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    this.size = 26,
    this.selected = false,
    this.onTap,
    this.tooltip,
  });

  final Color color;
  final double size;
  final bool selected;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).dividerColor;
    final swatch = Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: borderColor, width: selected ? 2.5 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(width: size, height: size),
      ),
    );
    if (tooltip == null) return swatch;
    return Tooltip(message: tooltip!, child: swatch);
  }
}

class _SaturationValuePicker extends StatelessWidget {
  const _SaturationValuePicker({required this.hsv, required this.onChanged});

  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        return GestureDetector(
          onPanDown: (details) => _update(details.localPosition, width, height),
          onPanUpdate: (details) =>
              _update(details.localPosition, width, height),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CustomPaint(
              size: Size(width, height),
              painter: _SvPainter(hsv: hsv),
              child: Stack(
                children: [
                  Positioned(
                    left: (hsv.saturation * width).clamp(0.0, width) - 7,
                    top: ((1 - hsv.value) * height).clamp(0.0, height) - 7,
                    child: IgnorePointer(
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: hsv.toColor(),
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(blurRadius: 2, color: Colors.black38),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _update(Offset local, double width, double height) {
    final s = (local.dx / width).clamp(0.0, 1.0);
    final v = (1 - local.dy / height).clamp(0.0, 1.0);
    onChanged(hsv.withSaturation(s).withValue(v));
  }
}

class _SvPainter extends CustomPainter {
  _SvPainter({required this.hsv});

  final HSVColor hsv;

  @override
  void paint(Canvas canvas, Size size) {
    final hueColor = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor();
    final sat = Paint()
      ..shader = LinearGradient(
        colors: [Colors.white, hueColor],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, sat);

    final val = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.transparent, Colors.black],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, val);

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.black26,
    );
  }

  @override
  bool shouldRepaint(covariant _SvPainter oldDelegate) =>
      oldDelegate.hsv.hue != hsv.hue ||
      oldDelegate.hsv.saturation != hsv.saturation ||
      oldDelegate.hsv.value != hsv.value;
}

class _HueSlider extends StatelessWidget {
  const _HueSlider({required this.hue, required this.onChanged});

  final double hue;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          onPanDown: (details) => _update(details.localPosition.dx, width),
          onPanUpdate: (details) => _update(details.localPosition.dx, width),
          child: CustomPaint(
            size: Size(width, constraints.maxHeight),
            painter: const _HuePainter(),
            child: Align(
              alignment: Alignment((hue / 360) * 2 - 1, 0),
              child: Container(
                width: 10,
                height: constraints.maxHeight,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: Colors.black54),
                  boxShadow: const [
                    BoxShadow(blurRadius: 2, color: Colors.black26),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _update(double dx, double width) {
    onChanged(((dx / width).clamp(0.0, 1.0) * 360).clamp(0.0, 359.9));
  }
}

class _HuePainter extends CustomPainter {
  const _HuePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final colors = List<Color>.generate(
      7,
      (i) => HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
    );
    final paint = Paint()
      ..shader = LinearGradient(
        colors: colors,
      ).createShader(Offset.zero & size);
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
