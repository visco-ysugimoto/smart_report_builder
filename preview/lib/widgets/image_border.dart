import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/project_json.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/widgets/formatted_slide_text.dart';
import 'package:smart_report_preview/widgets/slide_project.dart';

/// PowerPoint と同じく、画像の外側に枠線を描く。
class ImageBorderPainter extends CustomPainter {
  const ImageBorderPainter({required this.border, required this.scale});

  final Map<String, dynamic> border;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    if (border['mode'] != 'solid' || size.isEmpty) return;
    final width = ((border['width'] as num?)?.toDouble() ?? 1) * scale;
    if (width <= 0) return;
    final paint = Paint()
      ..color = FormattedSlideText.colorOf(border['color'])
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeJoin = StrokeJoin.miter;
    final rect = (Offset.zero & size).inflate(width / 2);
    final style = border['style'] as String? ?? 'solid';
    canvas.save();
    if (style == 'solid') {
      canvas.drawRect(rect, paint);
    } else {
      final on = style == 'dot' ? width : width * 4;
      final off = style == 'dot' ? width : width * 3;
      final path = Path()..addRect(rect);
      for (final metric in path.computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += on + off) {
          canvas.drawPath(
            metric.extractPath(d, math.min(d + on, metric.length)),
            paint,
          );
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ImageBorderPainter oldDelegate) {
    final a = border;
    final b = oldDelegate.border;
    return scale != oldDelegate.scale ||
        a['mode'] != b['mode'] ||
        a['color'] != b['color'] ||
        a['width'] != b['width'] ||
        a['style'] != b['style'];
  }
}

class ImageBorderScope extends InheritedWidget {
  const ImageBorderScope({
    super.key,
    required this.master,
    required super.child,
  });

  final bool master;

  @override
  bool updateShouldNotify(ImageBorderScope oldWidget) =>
      master != oldWidget.master;
}

class ImageBorderControls extends StatefulWidget {
  const ImageBorderControls({
    super.key,
    required this.image,
    this.initialScope,
  });

  final PlacedElement image;
  final String? initialScope;

  @override
  State<ImageBorderControls> createState() => _ImageBorderControlsState();
}

class _ImageBorderControlsState extends State<ImageBorderControls> {
  late String? _scope = widget.initialScope;
  bool _working = false;
  String? _error;
  String? _message;
  final TextEditingController _color = TextEditingController();
  final TextEditingController _width = TextEditingController();
  final FocusNode _colorFocus = FocusNode();
  final FocusNode _widthFocus = FocusNode();

  String get _currentColor =>
      (widget.image.imageBorder?['color'] as String?) ?? '#000000';

  String get _currentWidth {
    final value = (widget.image.imageBorder?['width'] as num?) ?? 1;
    return value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();
  }

  @override
  void initState() {
    super.initState();
    _color.text = _currentColor;
    _width.text = _currentWidth;
  }

  @override
  void didUpdateWidget(covariant ImageBorderControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldColor =
        (oldWidget.image.imageBorder?['color'] as String?) ?? '#000000';
    if (oldColor != _currentColor && !_colorFocus.hasFocus) {
      _color.text = _currentColor;
    }
    final oldWidth = oldWidget.image.imageBorder?['width'];
    final newWidth = widget.image.imageBorder?['width'];
    if (oldWidth != newWidth && !_widthFocus.hasFocus) {
      _width.text = _currentWidth;
    }
  }

  @override
  void dispose() {
    _color.dispose();
    _width.dispose();
    _colorFocus.dispose();
    _widthFocus.dispose();
    super.dispose();
  }

  String _defaultScope() {
    final state = AppScope.stateOf(context);
    final master =
        context
            .dependOnInheritedWidgetOfExactType<ImageBorderScope>()
            ?.master ??
        false;
    return master || state.editAllSlides ? 'layout' : 'slide';
  }

  ({Map local, Map shared, int count}) _settings() {
    final state = AppScope.stateOf(context);
    Map asMap(Object? v) => v is Map ? v : const {};
    final key = 'border:${widget.image.elementId}';
    try {
      final project = asMap(decodeProjectJson(state.projectJson ?? '{}'));
      final slides = project['slides'];
      if (slides is List && slides.isNotEmpty) {
        final id =
            state.selectedSlideId ?? firstSlideIdInProject(state.projectJson);
        for (final raw in slides) {
          final item = asMap(raw);
          if ('${item['id']}' != id) continue;
          var master = asMap(project['contentMaster']);
          for (final layout in (project['layouts'] as List? ?? const [])) {
            if (asMap(layout)['id'] == item['layoutId']) {
              master = asMap(asMap(layout)['contentMaster']);
            }
          }
          return (
            local: asMap(asMap(asMap(item['slide'])['textFormats'])[key]),
            shared: asMap(asMap(master['textFormats'])[key]),
            count: slides
                .where((s) => asMap(s)['layoutId'] == item['layoutId'])
                .length,
          );
        }
      }
      return (
        local: asMap(asMap(asMap(project['slide'])['textFormats'])[key]),
        shared: asMap(
          asMap(asMap(project['contentMaster'])['textFormats'])[key],
        ),
        count: 1,
      );
    } on FormatException {
      return (local: const {}, shared: const {}, count: 1);
    }
  }

  Future<void> _apply(
    Map<String, Object?> changes, {
    bool reset = false,
  }) async {
    if (_working) return;
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    if (!state.hasOpenProject || state.busy) return;
    final scope = _scope ?? _defaultScope();
    final slide =
        state.selectedSlideId ?? firstSlideIdInProject(state.projectJson) ?? '';
    setState(() {
      _working = true;
      _error = null;
      _message = null;
    });
    try {
      final data = await service.textFormat({
        'slide': slide,
        'target': 'border:${widget.image.elementId}',
        'scope': scope,
        'action': reset ? 'reset' : 'set',
        'changes': changes,
      });
      if (!mounted) return;
      final protected = (data['protected'] as List? ?? const []).join('、');
      setState(() {
        _message = protected.isEmpty ? null : '個別修正を保持：$protectedページ';
        if (!_colorFocus.hasFocus) _color.text = _currentColor;
        if (!_widthFocus.hasFocus) _width.text = _currentWidth;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FormatException ? error.message : error.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _submitColor() {
    var value = _color.text.trim().toUpperCase();
    if (!value.startsWith('#')) value = '#$value';
    if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(value)) {
      setState(() => _error = '枠線の色は #RRGGBB で指定してください');
      return;
    }
    if (widget.image.imageBorder?['mode'] == 'solid' &&
        value == _currentColor) {
      return;
    }
    _apply({'borderMode': 'solid', 'borderColor': value});
  }

  void _submitWidth() {
    final text = _width.text.trim().replaceAll('．', '.').replaceAll('。', '.');
    final normalized = String.fromCharCodes(
      text.codeUnits.map(
        (c) => c >= 0xFF10 && c <= 0xFF19 ? c - 0xFF10 + 0x30 : c,
      ),
    );
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite || value < 0.25 || value > 20) {
      setState(() => _error = '枠線の太さは0.25〜20 ptで指定してください');
      return;
    }
    final current = (widget.image.imageBorder?['width'] as num?) ?? 1;
    if (widget.image.imageBorder?['mode'] == 'solid' && value == current) {
      return;
    }
    _apply({'borderMode': 'solid', 'borderWidth': value});
  }

  Widget _dropdown(
    String id,
    String label,
    String value,
    List<(String, String)> items,
    ValueChanged<String> changed,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DropdownButtonFormField<String>(
        key: ValueKey('$id:$value'),
        initialValue: value,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(isDense: true, labelText: label),
        items: [
          for (final item in items)
            DropdownMenuItem(
              value: item.$1,
              child: Text(item.$2, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (next) {
          if (next != null && next != value) changed(next);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final border = widget.image.imageBorder;
    final mode = border?['mode'] as String? ?? 'default';
    final scope = _scope ?? _defaultScope();
    final settings = _settings();
    final available = state.hasOpenProject;
    const colors = [
      '#000000',
      '#FFFFFF',
      '#666666',
      '#FF0000',
      '#2F6BFF',
      '#2E7D32',
      '#EF6C00',
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: AbsorbPointer(
        absorbing: _working || state.busy || !available,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('画像の枠線', style: theme.textTheme.labelLarge),
            _dropdown(
              'image-border-scope',
              '適用範囲',
              scope,
              [('slide', 'このページだけ'), ('layout', '同じ型の全ページ（${settings.count}）')],
              (value) => setState(() {
                _scope = value;
                _error = null;
                _message = null;
              }),
            ),
            _dropdown('image-border-mode', '枠線', mode, const [
              ('default', '既定（従来の表示）'),
              ('none', 'なし'),
              ('solid', 'あり'),
            ], (value) => _apply({'borderMode': value})),
            if (mode == 'default')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '既定では、プレビューに薄い枠線を表示し、PPTXには枠線を付けません。',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final color in colors)
                  Tooltip(
                    message: color,
                    child: InkWell(
                      key: Key('image-border-color:$color'),
                      onTap: () {
                        _color.text = color;
                        _apply({'borderMode': 'solid', 'borderColor': color});
                      },
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: FormattedSlideText.colorOf(color),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: mode == 'solid' && color == _currentColor
                                ? scheme.primary
                                : scheme.outline,
                            width: mode == 'solid' && color == _currentColor
                                ? 2.5
                                : 1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Focus(
                    onFocusChange: (focused) {
                      if (!focused &&
                          mounted &&
                          _color.text.trim().toUpperCase() != _currentColor) {
                        _submitColor();
                      }
                    },
                    child: TextField(
                      key: const Key('image-border-color-input'),
                      controller: _color,
                      focusNode: _colorFocus,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '色',
                      ),
                      onSubmitted: (_) => _submitColor(),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Focus(
                    onFocusChange: (focused) {
                      if (!focused &&
                          mounted &&
                          _width.text.trim() != _currentWidth) {
                        _submitWidth();
                      }
                    },
                    child: TextField(
                      key: const Key('image-border-width'),
                      controller: _width,
                      focusNode: _widthFocus,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: '太さ',
                        suffixText: 'pt',
                      ),
                      onSubmitted: (_) => _submitWidth(),
                    ),
                  ),
                ),
              ],
            ),
            _dropdown(
              'image-border-style',
              '線の種類',
              border?['style'] as String? ?? 'solid',
              const [('solid', '実線'), ('dash', '破線'), ('dot', '点線')],
              (value) => _apply({'borderMode': 'solid', 'borderStyle': value}),
            ),
            if (settings.local.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'このページは個別に設定しています。一括変更でも保持します。',
                  style: TextStyle(fontSize: 12, color: scheme.primary),
                ),
              ),
            if ((scope == 'slide' && settings.local.isNotEmpty) ||
                (scope == 'layout' && settings.shared.isNotEmpty))
              TextButton(
                key: const Key('image-border-reset'),
                onPressed: () => _apply(const {}, reset: true),
                child: Text(
                  scope == 'slide' ? 'このページの枠線の個別設定を解除' : '共通の枠線設定を解除',
                ),
              ),
            if (_message != null)
              Text(
                _message!,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            if (_error != null)
              Text(
                _error!,
                key: const Key('image-border-error'),
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
          ],
        ),
      ),
    );
  }
}
