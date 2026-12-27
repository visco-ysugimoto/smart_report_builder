import 'package:flutter/material.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/widgets/image_border.dart';
import 'package:smart_report_preview/widgets/slide_project.dart';

/// 選択中の画像枠の位置と寸法だけを自動配置に戻す。
class ImagePlacementReset extends StatefulWidget {
  const ImagePlacementReset({super.key, required this.frameId, this.scope});

  final String frameId;
  final String? scope;

  @override
  State<ImagePlacementReset> createState() => _ImagePlacementResetState();
}

class _ImagePlacementResetState extends State<ImagePlacementReset> {
  bool _working = false;

  Future<void> _reset(String? slideId) async {
    if (_working) return;
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    setState(() => _working = true);
    try {
      await service.resetImagePlacement(
        frameId: widget.frameId,
        slideId: slideId,
      );
    } catch (error) {
      state.setError(error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final master =
        context
            .dependOnInheritedWidgetOfExactType<ImageBorderScope>()
            ?.master ??
        false;
    final scope =
        widget.scope ?? (master || state.editAllSlides ? 'layout' : 'slide');
    final slideId = scope == 'layout'
        ? null
        : state.selectedSlideId ?? firstSlideIdInProject(state.projectJson);
    final description = scope == 'layout'
        ? '同じ型のページで、この画像枠だけを元の自動配置に戻します。画像・枠線・見出し・拡大範囲は保持します。'
        : 'このページのこの画像枠だけを元の自動配置に戻します。画像・枠線・見出し・拡大範囲は保持します。';
    return Tooltip(
      message: description,
      child: AbsorbPointer(
        absorbing: _working || state.busy,
        child: OutlinedButton.icon(
          key: Key('image-placement-reset:${widget.frameId}'),
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: state.hasOpenProject ? () => _reset(slideId) : null,
          icon: const Icon(Icons.restart_alt, size: 16),
          label: const Text(
            '配置を初期化',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
