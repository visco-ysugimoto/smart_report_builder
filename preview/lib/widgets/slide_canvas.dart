import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/app_shortcuts.dart';
import 'package:smart_report_preview/image_library.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/layout_result.dart';
import 'package:smart_report_preview/l10n/labels.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/color_choice_field.dart';
import 'package:smart_report_preview/widgets/fit_warning_badge.dart';
import 'package:smart_report_preview/widgets/formatted_slide_text.dart';
import 'package:smart_report_preview/widgets/header_title.dart';
import 'package:smart_report_preview/widgets/image_border.dart';
import 'package:smart_report_preview/widgets/image_placement_reset.dart';
import 'package:smart_report_preview/widgets/stable_slide_image.dart';
import 'package:smart_report_preview/widgets/image_facts.dart';
import 'package:smart_report_preview/widgets/token_chips.dart';

AppLocalizations get _l => AppLocale.current;

const _zoomColor = Color(0xFFFF0000);

/// 新 UI 向けの軽量なキャンバス。
///
/// LayoutResult を縦横 fit で描画し、画像枠へのクリック選択とライブラリ画像の
/// ドラッグドロップを受ける。右側の役割ドロップダウンは選択中の枠に対して表示する。
class SlideCanvas extends StatefulWidget {
  const SlideCanvas({
    required this.result,
    this.selectedFrameId,
    this.selectedFrameIds = const [],
    this.selectedPart = SelectedPart.frame,
    this.onSelectFrame,
    this.onDropLibraryImage,
    this.onMoveZoomRegion,
    this.onMoveText,
    this.onCaptionHeight,
    this.onResizeFrame,
    this.onDeleteText,
    this.textDeleteEnabled = false,
    this.zoomResetId,
    this.fitWarnings,
    super.key,
  });

  final LayoutResult? result;
  final String? selectedFrameId;
  final List<String> selectedFrameIds;
  final SelectedPart selectedPart;
  final void Function(String? id, {SelectedPart part, bool additive})?
  onSelectFrame;
  final Future<void> Function(String frameId, LibraryImage image)?
  onDropLibraryImage;
  final Future<void> Function(
    String zoomFrameId,
    double x,
    double y,
    double width,
    double height,
  )?
  onMoveZoomRegion;
  final Future<void> Function(
    String textId,
    double x,
    double y,
    double width,
    double height,
  )?
  onMoveText;
  final Future<void> Function(String textId, double height)? onCaptionHeight;
  final Future<void> Function(
    String frameId,
    double x,
    double y,
    double width,
    double height,
  )?
  onResizeFrame;
  final Future<void> Function(String textId)? onDeleteText;
  final bool textDeleteEnabled;
  final Object? zoomResetId;

  /// 'master' または 'expand'。全ページの収まり警告を左上にまとめる。
  final String? fitWarnings;

  @override
  State<SlideCanvas> createState() => _SlideCanvasState();
}

class _SlideCanvasState extends State<SlideCanvas> {
  static const _zoomStep = 1.25;
  static const _minZoom = 1.0;
  static const _maxZoom = 4.0;

  final FocusNode _focusNode = FocusNode(debugLabel: 'slide-canvas');
  final ScrollController _hScroll = ScrollController();
  final ScrollController _vScroll = ScrollController();
  double _zoom = 1.0;
  final GlobalKey _viewportKey = GlobalKey();
  Size _viewport = Size.zero;
  Offset? _pendingScroll;
  int _scrollGeneration = 0;

  @override
  void didUpdateWidget(covariant SlideCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoomResetId != widget.zoomResetId) {
      _zoom = 1.0;
      _pendingScroll = null;
      _scrollGeneration++;
      if (_hScroll.hasClients) _hScroll.jumpTo(0);
      if (_vScroll.hasClients) _vScroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _hScroll.dispose();
    _vScroll.dispose();
    super.dispose();
  }

  void _applyZoomStep(double factor) {
    final next = (_zoom * factor).clamp(_minZoom, _maxZoom);
    if ((next - _zoom).abs() < 0.001) return;
    setState(() => _zoom = next);
  }

  void _resetZoom() => setState(() {
    _zoom = 1.0;
    _pendingScroll = null;
    _scrollGeneration++;
  });

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    // Shift を押しながらのホイールは、従来どおり横方向の移動に使う。
    if (HardwareKeyboard.instance.isShiftPressed &&
        !HardwareKeyboard.instance.isControlPressed) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (
      pointerSignal,
    ) {
      if (pointerSignal is PointerScrollEvent) {
        _zoomAt(pointerSignal.position, pointerSignal.scrollDelta.dy);
      }
    });
  }

  void _zoomAt(Offset global, double dy) {
    final current = widget.result;
    final box = _viewportKey.currentContext?.findRenderObject();
    if (!mounted || current == null || box is! RenderBox || !box.hasSize) {
      return;
    }
    final delta = dy.clamp(-300.0, 300.0);
    final next = (_zoom * math.pow(1.25, -delta / 100.0))
        .clamp(_minZoom, _maxZoom)
        .toDouble();
    if ((next - _zoom).abs() < 0.0001) return;

    final slide = Size(current.slideWidthPt, current.slideHeightPt);
    final fit = _fitScale(_viewport, slide);
    final cursor = box.globalToLocal(global);
    final oldSize = Size(slide.width * fit * _zoom, slide.height * fit * _zoom);
    final oldScroll =
        _pendingScroll ??
        Offset(
          _hScroll.hasClients ? _hScroll.offset : 0,
          _vScroll.hasClients ? _vScroll.offset : 0,
        );
    final origin = _zoom > 1.0
        ? -oldScroll
        : Offset(
            (_viewport.width - oldSize.width) / 2,
            (_viewport.height - oldSize.height) / 2,
          );
    final ratio = next / _zoom;
    final newSize = Size(slide.width * fit * next, slide.height * fit * next);
    final desired = Offset(
      ((cursor.dx - origin.dx) * ratio - cursor.dx)
          .clamp(0.0, math.max(0.0, newSize.width - _viewport.width))
          .toDouble(),
      ((cursor.dy - origin.dy) * ratio - cursor.dy)
          .clamp(0.0, math.max(0.0, newSize.height - _viewport.height))
          .toDouble(),
    );
    final generation = ++_scrollGeneration;
    _pendingScroll = next > 1.0 ? desired : null;
    setState(() => _zoom = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _scrollGeneration) return;
      if (_zoom > 1.0) {
        if (_hScroll.hasClients) {
          _hScroll.jumpTo(
            desired.dx.clamp(
              _hScroll.position.minScrollExtent,
              _hScroll.position.maxScrollExtent,
            ),
          );
        }
        if (_vScroll.hasClients) {
          _vScroll.jumpTo(
            desired.dy.clamp(
              _vScroll.position.minScrollExtent,
              _vScroll.position.maxScrollExtent,
            ),
          );
        }
      }
      _pendingScroll = null;
    });
  }

  bool get _shortcutsEnabled => _focusNode.hasFocus && !isTextEditingFocused();

  double _fitScale(Size viewport, Size slide) {
    if (viewport.width <= 0 ||
        viewport.height <= 0 ||
        slide.width <= 0 ||
        slide.height <= 0) {
      return 1;
    }
    return (viewport.width / slide.width)
        .clamp(0.05, 4.0)
        .toDouble()
        .clamp(0.05, viewport.height / slide.height);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.result;
    if (current == null) {
      return Center(
        child: Text(_l.emptySlide, key: const Key('canvas-placeholder')),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return Shortcuts(
      shortcuts: canvasShortcutMap(),
      child: Actions(
        actions: <Type, Action<Intent>>{
          CanvasDeselectIntent: CallbackAction<CanvasDeselectIntent>(
            onInvoke: (_) {
              if (!_shortcutsEnabled) return null;
              widget.onSelectFrame?.call(null);
              return null;
            },
          ),
          CanvasDeleteIntent: CallbackAction<CanvasDeleteIntent>(
            onInvoke: (_) {
              if (!_shortcutsEnabled ||
                  !widget.textDeleteEnabled ||
                  widget.onDeleteText == null) {
                return null;
              }
              final id = widget.selectedFrameId;
              if (id == null) return null;
              unawaited(widget.onDeleteText!(id));
              return null;
            },
          ),
          CanvasZoomInIntent: CallbackAction<CanvasZoomInIntent>(
            onInvoke: (_) {
              if (!_shortcutsEnabled) return null;
              _applyZoomStep(_zoomStep);
              return null;
            },
          ),
          CanvasZoomOutIntent: CallbackAction<CanvasZoomOutIntent>(
            onInvoke: (_) {
              if (!_shortcutsEnabled) return null;
              _applyZoomStep(1 / _zoomStep);
              return null;
            },
          ),
          CanvasZoomFitIntent: CallbackAction<CanvasZoomFitIntent>(
            onInvoke: (_) {
              if (!_shortcutsEnabled) return null;
              _resetZoom();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _focusNode,
          child: Listener(
            key: _viewportKey,
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _focusNode.requestFocus(),
            onPointerSignal: _onPointerSignal,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _viewport = constraints.biggest;
                final slideSize = Size(
                  current.slideWidthPt,
                  current.slideHeightPt,
                );
                final fit = _fitScale(constraints.biggest, slideSize);
                final scale = fit * _zoom;
                final scaledSize = Size(
                  slideSize.width * scale,
                  slideSize.height * scale,
                );
                final board = SizedBox(
                  width: scaledSize.width,
                  height: scaledSize.height,
                  child: _SlideBoard(
                    result: current,
                    scale: scale,
                    selectedFrameId: widget.selectedFrameId,
                    selectedFrameIds: widget.selectedFrameIds,
                    selectedPart: widget.selectedPart,
                    onSelectFrame:
                        (
                          id, {
                          SelectedPart part = SelectedPart.frame,
                          bool additive = false,
                        }) {
                          widget.onSelectFrame?.call(
                            id,
                            part: part,
                            additive: additive,
                          );
                        },
                    onDropLibraryImage: widget.onDropLibraryImage,
                    onMoveZoomRegion: widget.onMoveZoomRegion,
                    onMoveText: widget.onMoveText,
                    onCaptionHeight: widget.onCaptionHeight,
                    onResizeFrame: widget.onResizeFrame,
                  ),
                );
                final percent = (100 * _zoom).round();
                Widget canvasChild;
                if (_zoom > 1.0) {
                  // 入れ子の Scrollbar は ScrollController が無いとつまみが動かない。
                  canvasChild = ScrollConfiguration(
                    behavior: const MaterialScrollBehavior().copyWith(
                      dragDevices: {
                        PointerDeviceKind.touch,
                        PointerDeviceKind.mouse,
                        PointerDeviceKind.trackpad,
                        PointerDeviceKind.stylus,
                      },
                    ),
                    child: Scrollbar(
                      controller: _hScroll,
                      thumbVisibility: true,
                      notificationPredicate: (notification) =>
                          notification.metrics.axis == Axis.horizontal,
                      child: SingleChildScrollView(
                        controller: _hScroll,
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: _viewport.width.isFinite
                                ? _viewport.width
                                : 0,
                          ),
                          child: Scrollbar(
                            controller: _vScroll,
                            thumbVisibility: true,
                            notificationPredicate: (notification) =>
                                notification.metrics.axis == Axis.vertical,
                            child: SingleChildScrollView(
                              controller: _vScroll,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: _viewport.height.isFinite
                                      ? _viewport.height
                                      : 0,
                                ),
                                child: Listener(
                                  behavior: HitTestBehavior.opaque,
                                  onPointerSignal: _onPointerSignal,
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    widthFactor: 1,
                                    heightFactor: 1,
                                    child: board,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                } else {
                  canvasChild = Center(child: board);
                }
                return Stack(
                  children: [
                    Positioned.fill(child: canvasChild),
                    if (widget.fitWarnings != null)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: FitWarningBadge(
                          result: current,
                          master: widget.fitWarnings == 'master',
                          color: scheme.error,
                          onSelect: (id) => widget.onSelectFrame?.call(id),
                        ),
                      )
                    else if (current.violations.isNotEmpty)
                      Positioned(
                        left: 8,
                        top: 8,
                        child: _ViolationBadge(
                          violations: current.violations,
                          elements: current.elements,
                          color: scheme.error,
                          onSelect: (id) => widget.onSelectFrame?.call(id),
                        ),
                      ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: _ZoomToolbar(
                        label: '$percent%',
                        onZoomOut: () => _applyZoomStep(1 / _zoomStep),
                        onZoomIn: () => _applyZoomStep(_zoomStep),
                        onFit: _resetZoom,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ZoomToolbar extends StatelessWidget {
  const _ZoomToolbar({
    required this.label,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onFit,
  });

  final String label;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onFit;

  @override
  Widget build(BuildContext context) {
    final l10n = _l;
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(8),
      color: Colors.white.withValues(alpha: 0.94),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              key: const Key('canvas-zoom-out'),
              tooltip: l10n.canvasZoomOut,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.remove, size: 18),
              onPressed: onZoomOut,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(label, key: const Key('canvas-zoom-label')),
            ),
            IconButton(
              key: const Key('canvas-zoom-in'),
              tooltip: l10n.canvasZoomIn,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.add, size: 18),
              onPressed: onZoomIn,
            ),
            IconButton(
              key: const Key('canvas-zoom-fit'),
              tooltip: l10n.canvasZoomFit,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.fit_screen, size: 18),
              onPressed: onFit,
            ),
          ],
        ),
      ),
    );
  }
}

class _SlideBoard extends StatefulWidget {
  const _SlideBoard({
    required this.result,
    required this.scale,
    required this.selectedFrameId,
    required this.selectedFrameIds,
    required this.selectedPart,
    required this.onSelectFrame,
    required this.onDropLibraryImage,
    required this.onMoveZoomRegion,
    required this.onMoveText,
    required this.onCaptionHeight,
    required this.onResizeFrame,
  });

  final LayoutResult result;
  final double scale;
  final String? selectedFrameId;
  final List<String> selectedFrameIds;
  final SelectedPart selectedPart;
  final void Function(String? id, {SelectedPart part, bool additive})
  onSelectFrame;
  final Future<void> Function(String frameId, LibraryImage image)?
  onDropLibraryImage;
  final Future<void> Function(
    String zoomFrameId,
    double x,
    double y,
    double width,
    double height,
  )?
  onMoveZoomRegion;
  final Future<void> Function(
    String textId,
    double x,
    double y,
    double width,
    double height,
  )?
  onMoveText;
  final Future<void> Function(String textId, double height)? onCaptionHeight;
  final Future<void> Function(
    String frameId,
    double x,
    double y,
    double width,
    double height,
  )?
  onResizeFrame;

  @override
  State<_SlideBoard> createState() => _SlideBoardState();
}

class _SlideBoardState extends State<_SlideBoard> {
  String? _dragZoomId;
  double? _dragX;
  double? _dragY;
  double? _dragW;
  double? _dragH;
  String? _dragTextId;
  double? _textX;
  double? _textY;
  double? _textW;
  double? _textH;
  String? _dragPictureId;
  double? _picX;
  double? _picY;
  double? _picW;
  double? _picH;
  bool _saving = false;

  LayoutResult get result => widget.result;
  double get scale => widget.scale;
  String? get selectedFrameId => widget.selectedFrameId;
  List<String> get selectedFrameIds => widget.selectedFrameIds;
  SelectedPart get selectedPart => widget.selectedPart;
  void Function(String? id, {SelectedPart part, bool additive})
  get onSelectFrame => widget.onSelectFrame;
  Future<void> Function(String textId, double height)? get onCaptionHeight =>
      widget.onCaptionHeight;
  Future<void> Function(String frameId, LibraryImage image)?
  get onDropLibraryImage => widget.onDropLibraryImage;

  bool _isFrameSelected(String id) =>
      selectedFrameIds.contains(id) || selectedFrameId == id;

  void _selectFrame(String? id, {SelectedPart part = SelectedPart.frame}) {
    final additive =
        part == SelectedPart.frame &&
        id != null &&
        (HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed);
    onSelectFrame(id, part: part, additive: additive);
  }

  Widget? _cachedBoard;
  List<Object?>? _boardDependencies;
  ThemeData? _boardTheme;
  Locale? _boardLocale;
  bool _boardDeferred = false;

  @override
  void setState(VoidCallback fn) {
    _cachedBoard = null;
    super.setState(fn);
  }

  @override
  Widget build(BuildContext context) {
    final visible = TickerMode.valuesOf(context).enabled;
    final theme = Theme.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    // 保持されている非表示の画面は、再表示するときに最新の配置へ更新する。
    if (!visible &&
        _cachedBoard != null &&
        _boardDependencies != null &&
        _boardTheme == theme &&
        _boardLocale == locale) {
      _boardDeferred = true;
      return _cachedBoard!;
    }
    final dependencies = <Object?>[
      result,
      scale,
      selectedFrameId,
      selectedPart,
      selectedFrameIds.length,
      ...selectedFrameIds,
      widget.onDropLibraryImage != null,
      widget.onMoveZoomRegion != null,
      widget.onMoveText != null,
      widget.onCaptionHeight != null,
      widget.onResizeFrame != null,
      theme,
      locale,
    ];
    if (!_boardDeferred &&
        _cachedBoard != null &&
        _boardDependencies != null &&
        listEquals(_boardDependencies, dependencies)) {
      return _cachedBoard!;
    }
    _boardDeferred = false;
    _boardTheme = theme;
    _boardLocale = locale;
    _boardDependencies = dependencies;
    return _cachedBoard = _buildBoard(context);
  }

  Widget _buildBoard(BuildContext context) {
    _renderingKeys.clear();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        onSelectFrame(null);
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Stack(
          children: [
            if (result.chromeImage != null && result.chromeImage!.isNotEmpty)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final dpr = MediaQuery.devicePixelRatioOf(context);
                    final cacheW = (constraints.maxWidth * dpr).round().clamp(
                      256,
                      2048,
                    );
                    return StableSlideImage(
                      path: result.chromeImage!,
                      cacheWidth: cacheW,
                    );
                  },
                ),
              ),
            if (result.titleText != null &&
                result.titleFrame != null &&
                result.titleFormat?['previewHeader'] is Map)
              _positioned(
                SlideRect(
                  x: result.titleFrame!.x,
                  y: ((result.titleFormat!['previewHeader'] as Map)['top'] as num)
                      .toDouble(),
                  width: result.titleFrame!.width,
                  height:
                      (((result.titleFormat!['previewHeader'] as Map)['bottom']
                                  as num)
                              .toDouble() -
                          ((result.titleFormat!['previewHeader'] as Map)['top']
                                  as num)
                              .toDouble()),
                ),
                child: IgnorePointer(
                  child: HeaderTitle(
                    key: const Key('formatted-title'),
                    format: result.titleFormat!,
                    scale: scale,
                  ),
                ),
              )
            else if (result.titleText != null && result.titleFrame != null)
              _positioned(
                result.titleFrame!,
                child: IgnorePointer(
                  child: result.titleFormat != null
                      ? FormattedSlideText(
                          key: const Key('formatted-title'),
                          format: result.titleFormat!,
                          scale: scale,
                        )
                      : Text(
                          result.titleText!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: (result.titleFontPt ?? 18) * scale,
                            height: 1.1,
                            color: _hex(result.titleColor),
                          ),
                        ),
                ),
              ),
            for (final element in result.elements)
              ..._renderKeyedElement(context, element),
          ],
        ),
      ),
    );
  }

  List<Widget> _renderElement(BuildContext context, PlacedElement element) {
    switch (element.kind) {
      case 'image_frame':
        return _frame(context, element);
      case 'text':
        return [_text(context, element)];
      case 'table':
        return [_table(context, element)];
      case 'roi':
        return [_roi(element)];
      default:
        return const [];
    }
  }

  List<Widget> _frame(BuildContext context, PlacedElement element) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _isFrameSelected(element.elementId);
    final hasImage = element.contentRect != null && element.assetPath != null;
    final child = DragTarget<LibraryImage>(
      onWillAcceptWithDetails: (_) => element.fitMode == 'contain',
      onAcceptWithDetails: (details) async {
        await onDropLibraryImage?.call(element.elementId, details.data);
      },
      builder: (context, candidate, rejected) {
        final isHovering = candidate.isNotEmpty;
        if (hasImage && !isHovering) return const SizedBox.expand();
        return GestureDetector(
          onTap: () => _selectFrame(element.elementId),
          child: Container(
            decoration: BoxDecoration(
              color: isHovering
                  ? scheme.primaryContainer.withValues(alpha: 0.3)
                  : scheme.surfaceContainerLow,
              border: Border.all(
                color: isHovering || selected
                    ? scheme.primary
                    : scheme.outline.withValues(alpha: 0.6),
                width: isHovering || selected ? 2 : 1,
              ),
            ),
            child: hasImage
                ? null
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            element.fitMode == 'roi'
                                ? Icons.center_focus_strong
                                : Icons.image_outlined,
                            size: 18,
                            color: scheme.outline,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            element.fitMode == 'roi'
                                ? _l.selectZoomSource
                                : element.displayName,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: AppTheme.badgeSize,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        );
      },
    );
    final headingSelected =
        element.elementId == selectedFrameId &&
        selectedPart == SelectedPart.heading &&
        selectedFrameIds.length <= 1;
    final imageSelected = selected && !headingSelected;
    final accessibleChild = Semantics(
      label: element.displayName,
      button: true,
      selected: imageSelected,
      child: child,
    );
    final widgets = <Widget>[
      _positioned(element.frame, child: accessibleChild),
    ];
    if (hasImage) widgets.add(_picture(context, element, imageSelected));
    final label = _shownLabel(element);
    final heading = (element.renderedText ?? element.text ?? '').trim();
    if (label != null && heading.isNotEmpty) {
      widgets.add(
        _positioned(
          label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () =>
                _selectFrame(element.elementId, part: SelectedPart.heading),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: headingSelected
                    ? Border.all(color: scheme.primary, width: 1.5)
                    : null,
              ),
              child: element.textFormat != null
                  ? FormattedSlideText(
                      key: Key('formatted-heading:${element.elementId}'),
                      format: element.textFormat!,
                      scale: scale,
                    )
                  : Text(
                      heading,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: element.textAnchor == 'below'
                          ? TextAlign.center
                          : TextAlign.start,
                      style: TextStyle(
                        fontSize: (element.fontPt ?? 14) * scale,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                        color: scheme.onSurface,
                      ),
                    ),
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  Widget _picture(BuildContext context, PlacedElement element, bool selected) {
    final scheme = Theme.of(context).colorScheme;
    final imageBorder = element.imageBorder;
    final box = Container(
      decoration: imageBorder != null
          ? null
          : BoxDecoration(
              border: Border.all(
                color: selected
                    ? scheme.primary
                    : scheme.outline.withValues(alpha: 0.45),
                width: selected ? 2 : 1,
              ),
            ),
      child: element.fitMode == 'roi' && _shownCrop(element) != null
          ? _CroppedImage(path: element.assetPath!, crop: _shownCrop(element)!)
          : LayoutBuilder(
              builder: (context, constraints) {
                final dpr = MediaQuery.devicePixelRatioOf(context);
                final cacheW = (constraints.maxWidth * dpr * 1.2).round().clamp(
                  400,
                  1600,
                );
                return StableSlideImage(
                  path: element.assetPath!,
                  cacheWidth: cacheW,
                );
              },
            ),
    );
    // 画像の上に載せた GestureDetector が枠の DragTarget を遮るため、
    // 差し替え用の受け口を画像側にも置く。
    final picture = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => _selectFrame(element.elementId),
            onPanStart: element.groupFrame == null
                ? null
                : (_) => _beginPicture(element),
            onPanUpdate: (details) => _movePicture(details.delta),
            onPanEnd: (_) => _commitPicture(),
            onPanCancel: _commitPicture,
            child: MouseRegion(
              cursor: element.groupFrame == null
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.move,
              child: box,
            ),
          ),
        ),
        if (imageBorder != null) ...[
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: Key('image-border:${element.elementId}'),
                painter: ImageBorderPainter(border: imageBorder, scale: scale),
              ),
            ),
          ),
          if (selected)
            for (final offset in [
              imageBorder['mode'] == 'solid'
                  ? 3 +
                        ((imageBorder['width'] as num?)?.toDouble() ?? 1) *
                            scale
                  : 3.0,
            ])
              Positioned(
                left: -offset,
                top: -offset,
                right: -offset,
                bottom: -offset,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: scheme.primary, width: 2),
                    ),
                  ),
                ),
              ),
        ],
        Positioned.fill(child: ImageMarkOverlay(element: element)),
        if (selected && element.groupFrame != null)
          for (final handle in const [
            (horizontal: -1, vertical: 0),
            (horizontal: 1, vertical: 0),
            (horizontal: 0, vertical: -1),
            (horizontal: 0, vertical: 1),
            (horizontal: -1, vertical: -1),
            (horizontal: 1, vertical: -1),
            (horizontal: 1, vertical: 1),
            (horizontal: -1, vertical: 1),
          ])
            _pictureHandle(element, handle.horizontal, handle.vertical),
      ],
    );
    final canReplace =
        element.fitMode == 'contain' && onDropLibraryImage != null;
    final child = canReplace
        ? DragTarget<LibraryImage>(
            onWillAcceptWithDetails: (_) => true,
            onAcceptWithDetails: (details) async {
              await onDropLibraryImage!(element.elementId, details.data);
            },
            builder: (context, candidate, rejected) {
              final isHovering = candidate.isNotEmpty;
              return Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  picture,
                  if (isHovering)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.3),
                          border: Border.all(color: scheme.primary, width: 2),
                        ),
                      ),
                    ),
                ],
              );
            },
          )
        : picture;
    return _positioned(
      _pictureBox(element),
      child: Semantics(
        label: element.displayName,
        button: true,
        selected: selected,
        child: child,
      ),
    );
  }

  SlideRect _pictureBox(PlacedElement element) {
    if (_dragPictureId == element.elementId &&
        _picX != null &&
        _picY != null &&
        _picW != null &&
        _picH != null) {
      return SlideRect(x: _picX!, y: _picY!, width: _picW!, height: _picH!);
    }
    return pictureBox(element);
  }

  void _beginPicture(PlacedElement element) {
    if (_saving || element.groupFrame == null) return;
    final box = pictureBox(element);
    setState(() {
      _dragPictureId = element.elementId;
      _picX = box.x;
      _picY = box.y;
      _picW = box.width;
      _picH = box.height;
    });
    _selectFrame(element.elementId);
  }

  void _movePicture(Offset delta) {
    final element = _draggedPicture();
    if (_saving || element == null || element.groupFrame == null) return;
    final next = movePicture(
      SlideRect(x: _picX!, y: _picY!, width: _picW!, height: _picH!),
      element.groupFrame!,
      delta.dx / scale,
      delta.dy / scale,
    );
    setState(() {
      _picX = next.x;
      _picY = next.y;
      _picW = next.width;
      _picH = next.height;
    });
  }

  Widget _pictureHandle(PlacedElement element, int horizontal, int vertical) {
    const size = 12.0;
    return Align(
      alignment: Alignment(horizontal.toDouble(), vertical.toDouble()),
      child: MouseRegion(
        cursor: _resizeCursor(horizontal, vertical),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _beginPicture(element),
          onPanUpdate: (details) =>
              _resizePicture(details.delta, horizontal, vertical),
          onPanEnd: (_) => _commitPicture(),
          onPanCancel: _commitPicture,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _resizePicture(Offset delta, int horizontal, int vertical) {
    final element = _draggedPicture();
    if (_saving || element == null || element.groupFrame == null) return;
    final next = resizePicture(
      SlideRect(x: _picX!, y: _picY!, width: _picW!, height: _picH!),
      element.groupFrame!,
      dx: delta.dx / scale,
      dy: delta.dy / scale,
      horizontal: horizontal,
      vertical: vertical,
    );
    setState(() {
      _picX = next.x;
      _picY = next.y;
      _picW = next.width;
      _picH = next.height;
    });
  }

  PlacedElement? _draggedPicture() {
    final id = _dragPictureId;
    if (id == null || _picX == null) return null;
    for (final element in result.elements) {
      if (element.elementId == id) return element;
    }
    return null;
  }

  SlideRect? _shownLabel(PlacedElement element) {
    final label = element.labelFrame;
    if (label == null) return null;
    if (_dragPictureId != element.elementId || _picX == null || _picY == null)
      return label;
    final origin = pictureBox(element);
    final picture = SlideRect(
      x: _picX!,
      y: _picY!,
      width: _picW!,
      height: _picH!,
    );
    final moved =
        (picture.width - origin.width).abs() < 0.5 &&
        (picture.height - origin.height).abs() < 0.5;
    if (moved) {
      return SlideRect(
        x: label.x + picture.x - origin.x,
        y: label.y + picture.y - origin.y,
        width: label.width,
        height: label.height,
      );
    }
    final below = element.textAnchor == 'below';
    return SlideRect(
      x: picture.x,
      y: below ? picture.y + picture.height : picture.y - label.height,
      width: picture.width,
      height: label.height,
    );
  }

  Future<void> _commitPicture() async {
    final element = _draggedPicture();
    final group = element?.groupFrame;
    if (_saving || element == null || group == null || _picX == null) return;
    final picture = SlideRect(
      x: _picX!,
      y: _picY!,
      width: _picW!,
      height: _picH!,
    );
    // 移動・拡大縮小のどちらも、画面上で操作した画像そのものの位置と大きさを保存する。
    final slot = movePicture(picture, group, 0, 0);
    final normalized = normalizePicture(slot, group);
    _saving = true;
    try {
      await widget.onResizeFrame?.call(
        element.elementId,
        normalized.x,
        normalized.y,
        normalized.width,
        normalized.height,
      );
    } finally {
      if (mounted) {
        setState(() {
          _dragPictureId = null;
          _picX = null;
          _picY = null;
          _picW = null;
          _picH = null;
          _saving = false;
        });
      }
    }
  }

  Widget _text(BuildContext context, PlacedElement element) {
    final text = (element.renderedText ?? element.text ?? '').trim();
    final scheme = Theme.of(context).colorScheme;
    final frame = _textFrame(element);
    final movable = element.roleId == 'note';
    final caption = element.roleId == 'caption';
    final selected =
        (movable || caption) && element.elementId == selectedFrameId;
    final stroke = parseHexColor(element.strokeColor);
    final fontColor = parseHexColor(element.fontColor) ?? scheme.onSurface;
    final border = selected
        ? Border.all(color: scheme.primary, width: 2)
        : (stroke == null ? null : Border.all(color: stroke, width: 1));
    final box = element.textFormat != null && text.isNotEmpty
        ? Container(
            decoration: const BoxDecoration(color: Colors.white),
            foregroundDecoration: BoxDecoration(border: border),
            child: FormattedSlideText(
              key: Key('formatted-text:${element.elementId}'),
              format: element.textFormat!,
              scale: scale,
            ),
          )
        : Container(
            padding: EdgeInsets.all(6 * scale),
            decoration: BoxDecoration(
              color: Colors.white,
              border: selected
                  ? Border.all(color: scheme.primary, width: 2)
                  : (stroke == null
                        ? null
                        : Border.all(color: stroke, width: 1)),
            ),
            child: Text(
              text.isEmpty ? _l.captionPlaceholder : text,
              softWrap: true,
              style: TextStyle(
                fontSize: (element.fontPt ?? 16) * scale,
                color: text.isEmpty ? scheme.outline : fontColor,
                fontStyle: text.isEmpty ? FontStyle.italic : FontStyle.normal,
                height: 1.25,
              ),
            ),
          );
    if (caption) {
      return _positioned(
        frame,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => _selectFrame(element.elementId),
                child: box,
              ),
            ),
            if (selected && onCaptionHeight != null)
              for (final vertical in const [-1, 1])
                _textResizeHandle(element, 0, vertical, caption: true),
          ],
        ),
      );
    }
    if (!movable) {
      return _positioned(frame, child: box);
    }
    return _positioned(
      frame,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => _selectFrame(element.elementId),
              onPanStart: (_) => _beginTextDrag(element),
              onPanUpdate: (details) => _dragText(details.delta),
              onPanEnd: (_) => _commitTextDrag(),
              onPanCancel: _commitTextDrag,
              child: MouseRegion(cursor: SystemMouseCursors.move, child: box),
            ),
          ),
          if (selected)
            for (final handle in const [
              (horizontal: -1, vertical: 0),
              (horizontal: 1, vertical: 0),
              (horizontal: 0, vertical: -1),
              (horizontal: 0, vertical: 1),
              (horizontal: -1, vertical: -1),
              (horizontal: 1, vertical: -1),
              (horizontal: 1, vertical: 1),
              (horizontal: -1, vertical: 1),
            ])
              _textResizeHandle(element, handle.horizontal, handle.vertical),
        ],
      ),
    );
  }

  SlideRect _textFrame(PlacedElement element) {
    if (_dragTextId != element.elementId ||
        _textX == null ||
        _textY == null ||
        _textW == null ||
        _textH == null) {
      return element.frame;
    }
    return SlideRect(x: _textX!, y: _textY!, width: _textW!, height: _textH!);
  }

  void _beginTextDrag(PlacedElement element) {
    if (_saving) return;
    final frame = element.frame;
    setState(() {
      _dragTextId = element.elementId;
      _textX = frame.x;
      _textY = frame.y;
      _textW = frame.width;
      _textH = frame.height;
    });
    _selectFrame(element.elementId);
  }

  void _dragText(Offset delta) {
    if (_saving || _textX == null || _textY == null) return;
    setState(() {
      _textX = _textX! + delta.dx / scale;
      _textY = _textY! + delta.dy / scale;
    });
  }

  Widget _textResizeHandle(
    PlacedElement element,
    int horizontal,
    int vertical, {
    bool caption = false,
  }) {
    const size = 12.0;
    return Align(
      alignment: Alignment(horizontal.toDouble(), vertical.toDouble()),
      child: MouseRegion(
        cursor: _resizeCursor(horizontal, vertical),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _beginTextDrag(element),
          onPanUpdate: (details) =>
              _resizeText(details.delta, horizontal, vertical),
          onPanEnd: (_) => caption ? _commitCaptionHeight() : _commitTextDrag(),
          onPanCancel: caption ? _commitCaptionHeight : _commitTextDrag,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(
                color: Theme.of(context).colorScheme.primary,
                width: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _resizeText(Offset delta, int horizontal, int vertical) {
    if (_saving ||
        _textX == null ||
        _textY == null ||
        _textW == null ||
        _textH == null)
      return;
    setState(() {
      var x = _textX!;
      var y = _textY!;
      var width = _textW!;
      var height = _textH!;
      final dx = delta.dx / scale;
      final dy = delta.dy / scale;
      if (horizontal < 0) {
        x += dx;
        width -= dx;
      } else if (horizontal > 0) {
        width += dx;
      }
      if (vertical < 0) {
        y += dy;
        height -= dy;
      } else if (vertical > 0) {
        height += dy;
      }
      if (width < _minTextWidth) {
        if (horizontal < 0) x -= _minTextWidth - width;
        width = _minTextWidth;
      }
      if (height < _minTextHeight) {
        if (vertical < 0) y -= _minTextHeight - height;
        height = _minTextHeight;
      }
      _textX = x;
      _textY = y;
      _textW = width;
      _textH = height;
    });
  }

  Future<void> _commitCaptionHeight() async {
    final id = _dragTextId;
    final height = _textH;
    if (_saving || id == null || height == null) return;
    _saving = true;
    try {
      await widget.onCaptionHeight?.call(id, height);
    } finally {
      if (mounted) {
        setState(() {
          _dragTextId = null;
          _textX = null;
          _textY = null;
          _textW = null;
          _textH = null;
          _saving = false;
        });
      }
    }
  }

  Future<void> _commitTextDrag() async {
    final id = _dragTextId;
    final x = _textX;
    final y = _textY;
    final width = _textW;
    final height = _textH;
    if (_saving ||
        id == null ||
        x == null ||
        y == null ||
        width == null ||
        height == null) {
      return;
    }
    _saving = true;
    try {
      await widget.onMoveText?.call(id, x, y, width, height);
    } finally {
      if (mounted) {
        setState(() {
          _dragTextId = null;
          _textX = null;
          _textY = null;
          _textW = null;
          _textH = null;
          _saving = false;
        });
      }
    }
  }

  Widget _table(BuildContext context, PlacedElement element) {
    final rows = element.tableRows ?? const <List<String>>[];
    return _positioned(
      element.frame,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Column(
          children: [
            for (final row in rows)
              Expanded(
                child: Row(
                  children: [
                    for (final cell in row)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Text(
                            cell,
                            style: TextStyle(
                              fontSize: AppTheme.captionSize * scale,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _roi(PlacedElement element) {
    final movable =
        element.zoomElementId != null &&
        element.zoomElementId == selectedFrameId;
    final frame = _roiFrame(element);
    final color = parseHexColor(element.strokeColor) ?? _zoomColor;
    final box = Container(
      decoration: BoxDecoration(
        border: Border.all(color: color, width: movable ? 2.5 : 1.5),
      ),
    );
    if (!movable) {
      return _positioned(frame, child: IgnorePointer(child: box));
    }
    return _positioned(
      frame,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: MouseRegion(
              cursor: SystemMouseCursors.move,
              child: GestureDetector(
                onPanStart: (_) => _beginDrag(element),
                onPanUpdate: (details) => _dragBy(element, details.delta),
                onPanEnd: (_) => _commitDrag(),
                onPanCancel: _commitDrag,
                child: box,
              ),
            ),
          ),
          for (final handle in const [
            (horizontal: -1, vertical: -1),
            (horizontal: 0, vertical: -1),
            (horizontal: 1, vertical: -1),
            (horizontal: 1, vertical: 0),
            (horizontal: 1, vertical: 1),
            (horizontal: 0, vertical: 1),
            (horizontal: -1, vertical: 1),
            (horizontal: -1, vertical: 0),
          ])
            _resizeHandle(element, handle.horizontal, handle.vertical),
        ],
      ),
    );
  }

  Widget _resizeHandle(PlacedElement element, int horizontal, int vertical) {
    const size = 12.0;
    return Align(
      alignment: Alignment(horizontal.toDouble(), vertical.toDouble()),
      child: MouseRegion(
        cursor: _resizeCursor(horizontal, vertical),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _beginDrag(element),
          onPanUpdate: (details) =>
              _resizeBy(element, details.delta, horizontal, vertical),
          onPanEnd: (_) => _commitDrag(),
          onPanCancel: _commitDrag,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(
                color: parseHexColor(element.strokeColor) ?? _zoomColor,
                width: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  MouseCursor _resizeCursor(int horizontal, int vertical) {
    if (horizontal == 0) return SystemMouseCursors.resizeUpDown;
    if (vertical == 0) return SystemMouseCursors.resizeLeftRight;
    if (horizontal == vertical) return SystemMouseCursors.resizeUpLeftDownRight;
    return SystemMouseCursors.resizeUpRightDownLeft;
  }

  SlideRect? _shownCrop(PlacedElement element) {
    final crop = element.crop;
    if (crop == null ||
        _dragZoomId == null ||
        _dragX == null ||
        _dragY == null ||
        _dragW == null ||
        _dragH == null) {
      return crop;
    }
    final matches = element.kind == 'roi'
        ? element.zoomElementId == _dragZoomId
        : element.elementId == _dragZoomId;
    if (!matches) return crop;
    return SlideRect(x: _dragX!, y: _dragY!, width: _dragW!, height: _dragH!);
  }

  SlideRect _roiFrame(PlacedElement element) {
    final crop = _shownCrop(element);
    final source = _contentOf(element.sourceElementId);
    if (crop == null || source == null || crop == element.crop)
      return element.frame;
    return SlideRect(
      x: source.x + crop.x * source.width,
      y: source.y + crop.y * source.height,
      width: crop.width * source.width,
      height: crop.height * source.height,
    );
  }

  SlideRect? _contentOf(String? elementId) {
    if (elementId == null) return null;
    for (final element in result.elements) {
      if (element.elementId == elementId && element.kind == 'image_frame') {
        return element.contentRect ?? element.frame;
      }
    }
    return null;
  }

  void _beginDrag(PlacedElement element) {
    final crop = element.crop;
    if (_saving || crop == null || element.zoomElementId == null) return;
    setState(() {
      _dragZoomId = element.zoomElementId;
      _dragX = crop.x;
      _dragY = crop.y;
      _dragW = crop.width;
      _dragH = crop.height;
    });
  }

  void _dragBy(PlacedElement element, Offset delta) {
    final crop = element.crop;
    final source = _contentOf(element.sourceElementId);
    if (_saving ||
        crop == null ||
        source == null ||
        source.width <= 0 ||
        source.height <= 0) {
      return;
    }
    final width = _dragW ?? crop.width;
    final height = _dragH ?? crop.height;
    final x = _clampOrigin(
      (_dragX ?? crop.x) + delta.dx / scale / source.width,
      width,
    );
    final y = _clampOrigin(
      (_dragY ?? crop.y) + delta.dy / scale / source.height,
      height,
    );
    setState(() {
      _dragZoomId = element.zoomElementId;
      _dragX = x;
      _dragY = y;
      _dragW = width;
      _dragH = height;
    });
  }

  void _resizeBy(
    PlacedElement element,
    Offset delta,
    int horizontal,
    int vertical,
  ) {
    final crop = element.crop;
    final source = _contentOf(element.sourceElementId);
    if (_saving ||
        crop == null ||
        source == null ||
        source.width <= 0 ||
        source.height <= 0) {
      return;
    }
    final dx = delta.dx / scale / source.width;
    final dy = delta.dy / scale / source.height;
    var x = _dragX ?? crop.x;
    var y = _dragY ?? crop.y;
    var width = _dragW ?? crop.width;
    var height = _dragH ?? crop.height;
    if (horizontal < 0) {
      final left = (x + dx).clamp(0.0, x + width - _minZoomSize);
      width = x + width - left;
      x = left;
    } else if (horizontal > 0) {
      width = (width + dx).clamp(_minZoomSize, 1 - x);
    }
    if (vertical < 0) {
      final top = (y + dy).clamp(0.0, y + height - _minZoomSize);
      height = y + height - top;
      y = top;
    } else if (vertical > 0) {
      height = (height + dy).clamp(_minZoomSize, 1 - y);
    }
    setState(() {
      _dragZoomId = element.zoomElementId;
      _dragX = x;
      _dragY = y;
      _dragW = width;
      _dragH = height;
    });
  }

  Future<void> _commitDrag() async {
    final zoomId = _dragZoomId;
    final x = _dragX;
    final y = _dragY;
    final width = _dragW;
    final height = _dragH;
    if (_saving ||
        zoomId == null ||
        x == null ||
        y == null ||
        width == null ||
        height == null) {
      return;
    }
    _saving = true;
    try {
      await widget.onMoveZoomRegion?.call(zoomId, x, y, width, height);
    } finally {
      if (mounted) {
        setState(() {
          _dragZoomId = null;
          _dragX = null;
          _dragY = null;
          _dragW = null;
          _dragH = null;
          _saving = false;
        });
      }
    }
  }

  double _clampOrigin(double value, double size) {
    final limit = (1 - size).clamp(0.0, 1.0);
    return value.clamp(0.0, limit);
  }

  static const double _minZoomSize = 0.02;
  static const double _minTextWidth = 48;
  static const double _minTextHeight = 24;

  String? _renderingKey;
  int _renderingPart = 0;
  final Set<String> _renderingKeys = {};

  List<Widget> _renderKeyedElement(
    BuildContext context,
    PlacedElement element,
  ) {
    _renderingKey = '${element.kind}:${element.elementId}';
    _renderingPart = 0;
    try {
      return _renderElement(context, element);
    } finally {
      _renderingKey = null;
    }
  }

  Widget _positioned(SlideRect rect, {required Widget child, Key? key}) {
    final rendering = _renderingKey;
    Key? elementKey = key;
    if (elementKey == null && rendering != null) {
      var id = 'slide-element:$rendering:${_renderingPart++}';
      while (!_renderingKeys.add(id)) {
        id = '$id#';
      }
      elementKey = ValueKey(id);
    }
    return Positioned(
      key: elementKey,
      left: rect.x * scale,
      top: rect.y * scale,
      width: rect.width * scale,
      height: rect.height * scale,
      child: child,
    );
  }

  Color _hex(String? value) {
    if (value == null || value.length != 7 || !value.startsWith('#')) {
      return const Color(0xFF1F2A44);
    }
    final rgb = int.tryParse(value.substring(1), radix: 16);
    if (rgb == null) return const Color(0xFF1F2A44);
    return Color(0xFF000000 | rgb);
  }
}

class _CroppedImage extends StatelessWidget {
  const _CroppedImage({required this.path, required this.crop});

  final String path;
  final SlideRect crop;

  @override
  Widget build(BuildContext context) {
    final widthFactor = crop.width <= 0 ? 1.0 : crop.width;
    final heightFactor = crop.height <= 0 ? 1.0 : crop.height;
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fullWidth = constraints.maxWidth / widthFactor;
          final fullHeight = constraints.maxHeight / heightFactor;
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final cacheW = (fullWidth * dpr).round().clamp(256, 2048);
          final cacheH = (fullHeight * dpr).round().clamp(256, 2048);
          return OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: fullWidth,
            maxWidth: fullWidth,
            minHeight: fullHeight,
            maxHeight: fullHeight,
            child: Transform.translate(
              offset: Offset(-crop.x * fullWidth, -crop.y * fullHeight),
              child: StableSlideImage(
                path: path,
                width: fullWidth,
                height: fullHeight,
                cacheWidth: cacheW,
                cacheHeight: cacheH,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 右ペインに出す対象。部品を選んでいないときはスライドのテンプレート。
enum InspectorFocus { template, image, heading, caption, text }

InspectorFocus inspectorFocus(AppState state) {
  final result = state.result;
  final frameId = state.selectedFrameId;
  if (result == null || frameId == null) return InspectorFocus.template;
  for (final element in result.elements) {
    if (element.elementId != frameId) continue;
    if (element.kind == 'image_frame') {
      return state.selectedPart == SelectedPart.heading
          ? InspectorFocus.heading
          : InspectorFocus.image;
    }
    if (element.kind == 'text') {
      return element.roleId == 'caption'
          ? InspectorFocus.caption
          : InspectorFocus.text;
    }
  }
  return InspectorFocus.template;
}

/// 選択中の画像枠の設定。画像本体と見出しで出す項目を分ける。
class SelectedFrameProperties extends StatelessWidget {
  const SelectedFrameProperties({super.key, this.part = SelectedPart.frame});

  final SelectedPart part;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final result = state.result;
    final frameId = state.selectedFrameId;
    if (result == null || frameId == null) return const SizedBox.shrink();
    PlacedElement? frame;
    for (final element in result.elements) {
      if (element.elementId == frameId && element.kind == 'image_frame') {
        frame = element;
        break;
      }
    }
    if (frame == null) return const SizedBox.shrink();
    final sources = [
      for (final element in result.elements)
        if (element.kind == 'image_frame' && element.fitMode == 'contain')
          element,
    ];
    PlacedElement? roi;
    for (final element in result.elements) {
      if (element.kind == 'roi' && element.zoomElementId == frame.elementId) {
        roi = element;
        break;
      }
    }
    final fact = imageFactForFrame(
      state.projectJson,
      state.selectedSlideId,
      frame.elementId,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        const Divider(height: 1),
        const SizedBox(height: 6),
        FramePropertyPanel(
          frame: frame,
          sourceFrames: sources,
          linkedRoi: roi,
          selectedFrameIds: state.selectedFrameIds,
          imageControls: part == SelectedPart.frame,
          headings: part == SelectedPart.heading,
          onRoleChange: (id, role) => service.pickRole(frameId: id, role: role),
          onZoomSource: (zoomId, sourceId) => service.linkZoomSource(
            zoomFrameId: zoomId,
            sourceFrameId: sourceId,
          ),
          onZoomColor: (zoomId, color) =>
              service.setZoomColor(zoomFrameId: zoomId, color: color),
          onHeading: (id, text) => service.setHeading(frameId: id, text: text),
          onHeadingPlace: (id, place) =>
              service.setHeadingPlace(frameId: id, place: place),
          onHeadingSize: (id, size) =>
              service.setHeadingSize(frameId: id, size: size),
          onResizeFrame: (id, x, y, width, height) => service.resizeFrame(
            frameId: id,
            x: x,
            y: y,
            width: width,
            height: height,
          ),
          onSplitFrame: (id, arrangement) =>
              service.splitFrame(frameId: id, arrangement: arrangement),
          onMergeFrames: (ids) => service.mergeFrames(frameIds: ids),
          onClose: () => state.selectFrame(null),
          resetControls: part == SelectedPart.frame
              ? ImagePlacementReset(
                  key: ValueKey(
                    'reset-placement:${state.projectPath}:${state.selectedSlideId}:${frame.elementId}',
                  ),
                  frameId: frame.elementId,
                )
              : null,
          borderControls: part == SelectedPart.frame
              ? ImageBorderControls(
                  key: ValueKey(
                    'image-border-controls:${state.projectPath}:${state.selectedSlideId}:${frame.elementId}',
                  ),
                  image: frame,
                )
              : null,
        ),
        if (part == SelectedPart.frame && fact != null) ...[
          const SizedBox(height: 6),
          ImageFactsPanel(fact: fact),
        ],
      ],
    );
  }
}

class FramePropertyPanel extends StatelessWidget {
  const FramePropertyPanel({
    super.key,
    required this.frame,
    required this.sourceFrames,
    required this.linkedRoi,
    this.selectedFrameIds = const [],
    required this.imageControls,
    required this.headings,
    required this.onRoleChange,
    required this.onZoomSource,
    required this.onZoomColor,
    required this.onHeading,
    required this.onHeadingPlace,
    required this.onHeadingSize,
    required this.onResizeFrame,
    required this.onSplitFrame,
    required this.onMergeFrames,
    required this.onClose,
    this.borderControls,
    this.resetControls,
  });

  final Widget? borderControls;
  final Widget? resetControls;
  final PlacedElement frame;
  final List<PlacedElement> sourceFrames;
  final PlacedElement? linkedRoi;
  final List<String> selectedFrameIds;
  final bool imageControls;
  final bool headings;
  final Future<void> Function(String frameId, String role)? onRoleChange;
  final Future<void> Function(String zoomFrameId, String sourceFrameId)?
  onZoomSource;
  final Future<void> Function(String zoomFrameId, String color)? onZoomColor;
  final Future<void> Function(String frameId, String text)? onHeading;
  final Future<void> Function(String frameId, String place)? onHeadingPlace;
  final Future<void> Function(String frameId, double size)? onHeadingSize;
  final Future<void> Function(
    String frameId,
    double x,
    double y,
    double width,
    double height,
  )?
  onResizeFrame;
  final Future<void> Function(String frameId, String arrangement)? onSplitFrame;
  final Future<void> Function(List<String> frameIds)? onMergeFrames;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final currentRole = _currentRole(frame);
    return Theme(
      data: theme.copyWith(
        visualDensity: VisualDensity.compact,
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  imageControls ? frame.displayName : _l.heading,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 16),
                onPressed: onClose,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          if (imageControls) ...[
            const SizedBox(height: 6),
            Text(_l.kind, style: theme.textTheme.labelSmall),
            const SizedBox(height: 2),
            DropdownButtonFormField<String>(
              key: const Key('frame-role-dropdown'),
              initialValue: currentRole,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                DropdownMenuItem(value: 'image', child: Text(_l.image)),
                DropdownMenuItem(value: 'zoom', child: Text(_l.zoomImage)),
              ],
              onChanged: (role) {
                if (role != null && role != currentRole) {
                  onRoleChange?.call(frame.elementId, role);
                }
              },
            ),
            if (imageControls && currentRole == 'zoom') ...[
              const SizedBox(height: 10),
              Text(
                _l.zoomSource,
                style: Theme.of(context).textTheme.labelSmall,
              ),
              const SizedBox(height: 4),
              if (sourceFrames.isEmpty)
                Text(
                  _l.noNormalFrame,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  key: Key(
                    'zoom-source:${frame.elementId}:${frame.sourceElementId}',
                  ),
                  isExpanded: true,
                  initialValue:
                      sourceFrames.any(
                        (item) => item.elementId == frame.sourceElementId,
                      )
                      ? frame.sourceElementId
                      : null,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: _l.zoomFrameHint,
                  ),
                  items: [
                    for (final source in sourceFrames)
                      DropdownMenuItem(
                        value: source.elementId,
                        child: Text(source.displayName),
                      ),
                  ],
                  onChanged: (sourceId) {
                    if (sourceId != null && sourceId != frame.sourceElementId) {
                      onZoomSource?.call(frame.elementId, sourceId);
                    }
                  },
                ),
              const SizedBox(height: 8),
              Text(
                _l.roiHint,
                style: TextStyle(
                  fontSize: AppTheme.badgeSize,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (linkedRoi != null) ...[
                const SizedBox(height: 10),
                Text(
                  _l.zoomFrameColor,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                const SizedBox(height: 4),
                ColorChoiceField(
                  fieldKey: Key(
                    'zoom-color:${frame.elementId}:${linkedRoi!.strokeColor}',
                  ),
                  value: linkedRoi!.strokeColor ?? '#FF0000',
                  allowNone: false,
                  fallback: '#FF0000',
                  onChanged: (color) =>
                      onZoomColor?.call(frame.elementId, color),
                ),
              ],
            ],
            if (currentRole == 'image') ...[
              const SizedBox(height: 8),
              if (selectedFrameIds.length > 1)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    _l.framesSelectedCount(selectedFrameIds.length),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Text(
                _l.mergeFramesHint,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (selectedFrameIds.length <= 1) ...[
                    OutlinedButton(
                      key: Key('frame-split-left-right:${frame.elementId}'),
                      onPressed: onSplitFrame == null
                          ? null
                          : () => onSplitFrame!(frame.elementId, 'left-right'),
                      child: Text(_l.splitFrameLeftRight),
                    ),
                    OutlinedButton(
                      key: Key('frame-split-top-bottom:${frame.elementId}'),
                      onPressed: onSplitFrame == null
                          ? null
                          : () => onSplitFrame!(frame.elementId, 'top-bottom'),
                      child: Text(_l.splitFrameTopBottom),
                    ),
                  ],
                  OutlinedButton(
                    key: Key('frame-merge:${frame.elementId}'),
                    onPressed:
                        onMergeFrames == null || selectedFrameIds.length < 2
                        ? null
                        : () => onMergeFrames!(selectedFrameIds),
                    child: Text(_l.mergeFrames),
                  ),
                ],
              ),
            ],
          ],
          if (imageControls && frame.assetPath != null) ...[
            const SizedBox(height: 4),
            Text(
              _l.assignment(_fileName(frame.assetPath!)),
              style: TextStyle(
                fontSize: AppTheme.badgeSize,
                color: scheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (imageControls &&
              frame.assetPath != null &&
              frame.groupFrame != null) ...[
            const SizedBox(height: 2),
            Tooltip(
              message: _l.dragResize,
              child: _PictureSizeRow(
                frame: frame,
                onResizeFrame: onResizeFrame,
              ),
            ),
          ],
          if (imageControls && resetControls != null) ...[
            const SizedBox(height: 4),
            resetControls!,
          ],
          if (headings || imageControls) ...[
            const SizedBox(height: 6),
            Text(_l.heading, style: theme.textTheme.labelSmall),
            const SizedBox(height: 2),
            _CommitTextField(
              key: ValueKey('heading-editor:${frame.elementId}'),
              fieldKey: Key('frame-heading:${frame.elementId}:${frame.text}'),
              initialValue: frame.text ?? '',
              hint: headingHintText(_l),
              showTokens: true,
              tokenLabel: _l.heading,
              onCommit: (value) => onHeading?.call(frame.elementId, value),
            ),
            const SizedBox(height: 4),
            DropdownButtonFormField<String>(
              key: Key(
                'frame-heading-place:${frame.elementId}:${frame.textAnchor}',
              ),
              initialValue: frame.textAnchor == 'below' ? 'below' : 'above',
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                DropdownMenuItem(
                  value: 'above',
                  child: Text(_l.aboveImage, overflow: TextOverflow.ellipsis),
                ),
                DropdownMenuItem(
                  value: 'below',
                  child: Text(_l.belowCenter, overflow: TextOverflow.ellipsis),
                ),
              ],
              onChanged: (place) {
                if (place != null &&
                    place !=
                        (frame.textAnchor == 'below' ? 'below' : 'above')) {
                  onHeadingPlace?.call(frame.elementId, place);
                }
              },
            ),
            if (headings) ...[
              const SizedBox(height: 6),
              Text(_l.headingSize, style: theme.textTheme.labelSmall),
              const SizedBox(height: 2),
              _SizeDropdown(
                fieldKey: Key(
                  'frame-heading-size:${frame.elementId}:${frame.fontPt}',
                ),
                value: (frame.fontPt ?? 14).round(),
                onChanged: (size) =>
                    onHeadingSize?.call(frame.elementId, size.toDouble()),
              ),
            ],
          ],
          if (imageControls) ?borderControls,
        ],
      ),
    );
  }

  String _currentRole(PlacedElement frame) {
    if (frame.fitMode == 'roi') return 'zoom';
    return 'image';
  }

  String _fileName(String path) {
    final sep = path.lastIndexOf(RegExp(r'[\\/]'));
    return sep < 0 ? path : path.substring(sep + 1);
  }
}

class _PictureSizeRow extends StatelessWidget {
  const _PictureSizeRow({required this.frame, required this.onResizeFrame});

  final PlacedElement frame;
  final Future<void> Function(
    String frameId,
    double x,
    double y,
    double width,
    double height,
  )?
  onResizeFrame;

  @override
  Widget build(BuildContext context) {
    final group = frame.groupFrame;
    return Row(
      children: [
        for (final (index, button) in [
          (
            0,
            _SizeButton(
              buttonKey: Key('frame-fit:${frame.elementId}'),
              label: _l.fitFrame,
              onPressed: group == null || onResizeFrame == null
                  ? null
                  : () => _apply(pictureBox(frame), group),
            ),
          ),
          (
            1,
            _SizeButton(
              buttonKey: Key('frame-smaller:${frame.elementId}'),
              label: _l.shrink,
              onPressed: group == null || onResizeFrame == null
                  ? null
                  : () => _apply(
                      scalePicture(pictureBox(frame), group, 0.87),
                      group,
                    ),
            ),
          ),
          (
            2,
            _SizeButton(
              buttonKey: Key('frame-larger:${frame.elementId}'),
              label: _l.enlarge,
              onPressed: group == null || onResizeFrame == null
                  ? null
                  : () => _apply(
                      scalePicture(pictureBox(frame), group, 1.15),
                      group,
                    ),
            ),
          ),
        ]) ...[
          if (index > 0) const SizedBox(width: 4),
          Expanded(child: button),
        ],
      ],
    );
  }

  void _apply(SlideRect box, SlideRect group) {
    final slot = movePicture(box, group, 0, 0);
    final normalized = normalizePicture(slot, group);
    onResizeFrame?.call(
      frame.elementId,
      normalized.x,
      normalized.y,
      normalized.width,
      normalized.height,
    );
  }
}

class _SizeButton extends StatelessWidget {
  const _SizeButton({
    required this.buttonKey,
    required this.label,
    required this.onPressed,
  });

  final Key buttonKey;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      key: buttonKey,
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onPressed,
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// 追加テキストの設定。スライド上のパネルではなく右側に置く。
class SelectedTextProperties extends StatelessWidget {
  const SelectedTextProperties({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final result = state.result;
    final frameId = state.selectedFrameId;
    if (result == null || frameId == null) return const SizedBox.shrink();
    PlacedElement? element;
    for (final item in result.elements) {
      if (item.elementId == frameId &&
          item.kind == 'text' &&
          item.roleId != 'caption') {
        element = item;
        break;
      }
    }
    if (element == null) return const SizedBox.shrink();
    final slideId = state.selectedSlideId;
    return _TextInspector(
      element: element,
      onTextBody: (id, text) =>
          service.setFreeText(textId: id, text: text, slideId: slideId),
      onTextSize: (id, size) =>
          service.setTextSize(textId: id, size: size, slideId: slideId),
      onTextBorder: (id, color) =>
          service.setTextBorder(textId: id, color: color, slideId: slideId),
      onTextColor: (id, color) =>
          service.setTextColor(textId: id, color: color, slideId: slideId),
      onDeleteText: (id) =>
          service.deleteFreeText(textId: id, slideId: slideId),
      onClose: () => state.selectFrame(null),
    );
  }
}

class _TextInspector extends StatelessWidget {
  const _TextInspector({
    required this.element,
    required this.onTextBody,
    required this.onTextSize,
    required this.onTextBorder,
    required this.onTextColor,
    required this.onDeleteText,
    required this.onClose,
  });

  final PlacedElement element;
  final Future<void> Function(String textId, String text)? onTextBody;
  final Future<void> Function(String textId, double size)? onTextSize;
  final Future<void> Function(String textId, String color)? onTextBorder;
  final Future<void> Function(String textId, String color)? onTextColor;
  final Future<void> Function(String textId)? onDeleteText;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text(_l.textLabel)),
            IconButton(
              icon: const Icon(Icons.close, size: 16),
              onPressed: onClose,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _CommitTextField(
          key: ValueKey('free-text-editor:${element.elementId}'),
          fieldKey: Key('free-text:${element.elementId}:${element.text}'),
          initialValue: element.text ?? '',
          hint: _l.textLabel,
          minLines: 3,
          maxLines: 8,
          showTokens: true,
          onCommit: (value) => onTextBody?.call(element.elementId, value),
        ),
        const SizedBox(height: 8),
        Text(_l.textSize, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 4),
        _SizeDropdown(
          fieldKey: Key(
            'free-text-size:${element.elementId}:${element.fontPt}',
          ),
          value: (element.fontPt ?? 16).round(),
          onChanged: (size) =>
              onTextSize?.call(element.elementId, size.toDouble()),
        ),
        const SizedBox(height: 8),
        Text(_l.textColor, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 4),
        ColorChoiceField(
          fieldKey: Key(
            'free-text-color:${element.elementId}:${element.fontColor}',
          ),
          value: element.fontColor ?? '#000000',
          allowNone: false,
          fallback: '#000000',
          onChanged: (color) => onTextColor?.call(element.elementId, color),
        ),
        const SizedBox(height: 8),
        Text(_l.boxBorderColor, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 4),
        ColorChoiceField(
          fieldKey: Key(
            'free-text-border:${element.elementId}:${element.strokeColor}',
          ),
          value: element.strokeColor ?? 'none',
          allowNone: true,
          onChanged: (color) => onTextBorder?.call(element.elementId, color),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: Key('free-text-delete:${element.elementId}'),
          onPressed: onDeleteText == null
              ? null
              : () => onDeleteText!.call(element.elementId),
          icon: const Icon(Icons.delete_outline, size: 16),
          label: Text(_l.deleteThisText),
        ),
        const SizedBox(height: 8),
        Text(
          _l.textDragHint,
          style: TextStyle(
            fontSize: AppTheme.badgeSize,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

const _textSizes = [9, 10, 11, 12, 14, 16, 18, 22, 28, 36];

class _SizeDropdown extends StatelessWidget {
  const _SizeDropdown({
    required this.fieldKey,
    required this.value,
    required this.onChanged,
  });

  final Key fieldKey;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = _textSizes.contains(value) ? value : 16;
    return DropdownButtonFormField<int>(
      key: fieldKey,
      initialValue: selected,
      isExpanded: true,
      isDense: true,
      decoration: const InputDecoration(isDense: true),
      items: [
        for (final size in _textSizes)
          DropdownMenuItem(value: size, child: Text('$size pt')),
      ],
      onChanged: (next) {
        if (next != null && next != selected) onChanged(next);
      },
    );
  }
}

class _CommitTextField extends StatefulWidget {
  const _CommitTextField({
    super.key,
    required this.fieldKey,
    required this.initialValue,
    required this.hint,
    required this.onCommit,
    this.minLines = 1,
    this.maxLines = 1,
    this.showTokens = false,
    this.tokenLabel,
  });

  final Key fieldKey;
  final String initialValue;
  final String hint;
  final ValueChanged<String> onCommit;
  final int minLines;
  final int maxLines;
  final bool showTokens;
  final String? tokenLabel;

  @override
  State<_CommitTextField> createState() => _CommitTextFieldState();
}

class _CommitTextFieldState extends State<_CommitTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  final FocusNode _focus = FocusNode();

  bool get _multiline => widget.maxLines != 1;

  @override
  void didUpdateWidget(covariant _CommitTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue &&
        _controller.text != widget.initialValue) {
      _controller.text = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() => widget.onCommit(_controller.text);

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      key: widget.fieldKey,
      controller: _controller,
      focusNode: widget.showTokens ? _focus : null,
      decoration: InputDecoration(isDense: true, hintText: widget.hint),
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      keyboardType: _multiline ? TextInputType.multiline : TextInputType.text,
      textInputAction: _multiline
          ? TextInputAction.newline
          : TextInputAction.done,
      onSubmitted: _multiline ? null : (_) => _commit(),
      onTapOutside: (_) => _commit(),
      onEditingComplete: _multiline ? _commit : null,
    );
    if (!widget.showTokens) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        field,
        TokenChips(
          key: widget.tokenLabel == null
              ? const Key('free-text-tokens')
              : const Key('heading-tokens'),
          controller: _controller,
          focusNode: _focus,
          tokens: titleTemplateTokens,
          label: widget.tokenLabel ?? _l.textLabel,
          onInserted: _commit,
          l10n: AppLocalizations.of(context),
          appendIfNoSelection: true,
        ),
      ],
    );
  }
}

class _ViolationBadge extends StatelessWidget {
  const _ViolationBadge({
    required this.violations,
    required this.elements,
    required this.color,
    required this.onSelect,
  });

  final List<LayoutViolation> violations;
  final List<PlacedElement> elements;
  final Color color;
  final ValueChanged<String?>? onSelect;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: _l.issueCount(violations.length),
      button: true,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          key: const Key('canvas-violations'),
          borderRadius: BorderRadius.circular(999),
          onTap: () => _show(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: color),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.warning_amber_outlined, size: 14, color: color),
                const SizedBox(width: 4),
                Text(
                  _l.issueCount(violations.length),
                  style: TextStyle(fontSize: AppTheme.badgeSize, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _show(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(_l.issueCount(violations.length)),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in violations)
                    ListTile(
                      key: Key(
                        'canvas-violation:${item.code}:${item.elementId}',
                      ),
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.error_outline, color: color),
                      title: Text(describeViolation(item, elements, _l)),
                      onTap: () {
                        Navigator.of(dialogContext).pop();
                        onSelect?.call(item.elementId);
                      },
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_l.close),
            ),
          ],
        );
      },
    );
  }
}
