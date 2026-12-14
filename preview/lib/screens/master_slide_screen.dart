import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
import 'package:smart_report_preview/widgets/layout_preset_bar.dart';
import 'package:smart_report_preview/widgets/notice_bar.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';

/// Step 2: 1 枚目を型として編集する画面。
///
/// 左: 画像トレイ、中央: プリセットバー + キャンバス、右: テンプレ入力、下部: 展開ボタン。
class MasterSlideScreen extends StatelessWidget {
  const MasterSlideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 1500;
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: NoticeOverlay(
            status: state.statusMessage,
            error: state.errorMessage,
            busy: state.busy,
            child: ImageTrayLayout(
              step: WorkflowStep.master,
              scope: 'master',
              trayKey: const Key('master-source-tray'),
              beside: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        const LayoutPresetBar(),
                        const SizedBox(height: 12),
                        Expanded(
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: SlideCanvas(
                                key: const Key('master-canvas'),
                                result: state.result,
                                selectedFrameId: state.selectedFrameId,
                                selectedPart: state.selectedPart,
                                onSelectFrame: state.selectFrame,
                                onDropLibraryImage: (frameId, image) async {
                                  await service.assignLibraryImage(
                                    frameId: frameId,
                                    image: image,
                                  );
                                },
                                onMoveZoomRegion:
                                    (zoomFrameId, x, y, width, height) async {
                                      await service.moveZoomRegion(
                                        zoomFrameId: zoomFrameId,
                                        x: x,
                                        y: y,
                                        width: width,
                                        height: height,
                                      );
                                    },
                                onCaptionHeight: (textId, height) async {
                                  await service.setCaptionHeight(height);
                                },
                                onMoveText:
                                    (textId, x, y, width, height) async {
                                      await service.moveFreeText(
                                        textId: textId,
                                        x: x,
                                        y: y,
                                        width: width,
                                        height: height,
                                      );
                                    },
                                onResizeFrame:
                                    (frameId, x, y, width, height) async {
                                      await service.resizeFrame(
                                        frameId: frameId,
                                        x: x,
                                        y: y,
                                        width: width,
                                        height: height,
                                      );
                                    },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppDims.gutter),
                  SizedBox(
                    width: compact ? 260 : AppDims.rightPaneWidth,
                    child: Column(
                      children: [
                        const Expanded(child: FindingEditor()),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          key: const Key('master-add-text'),
                          onPressed: state.busy
                              ? null
                              : () => service.addFreeText(),
                          icon: const Icon(Icons.text_fields, size: 16),
                          label: Text(AppLocalizations.of(context).addText),
                        ),
                        const SizedBox(height: 8),
                        _ExpandButton(
                          enabled:
                              !state.busy &&
                              state.hasOpenProject &&
                              state.totalLibraryImages >= 1,
                          onPressed: () => service.expandUsingLibrary(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExpandButton extends StatelessWidget {
  const _ExpandButton({required this.enabled, required this.onPressed});

  final bool enabled;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        key: const Key('expand-button'),
        onPressed: enabled ? () => onPressed() : null,
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
        icon: const Icon(Icons.auto_awesome_motion, size: 20),
        label: Text(l10n.expandWithTemplate),
      ),
    );
  }
}
