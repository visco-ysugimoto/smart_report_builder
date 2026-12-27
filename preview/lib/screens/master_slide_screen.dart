import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/widgets/disabled_reason.dart';
import 'package:smart_report_preview/widgets/finding_editor.dart';
import 'package:smart_report_preview/widgets/layout_preset_bar.dart';
import 'package:smart_report_preview/widgets/work_notice_slot.dart';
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
          child: ImageTrayLayout(
            step: WorkflowStep.master,
            scope: 'master',
            trayKey: const Key('master-source-tray'),
            noticeStatus: state.statusMessage,
            noticeError: state.errorMessage,
            noticeErrorDetail: state.errorDetail,
            noticeBusy: state.busy,
            onDismissNoticeError: state.dismissError,
            onDismissNoticeStatus: state.dismissStatus,
            beside: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Expanded(child: LayoutPresetBar()),
                          const SizedBox(width: 8),
                          WorkNoticeSlot(
                            status: state.statusMessage,
                            error: state.errorMessage,
                            errorDetail: state.errorDetail,
                            busy: state.busy,
                            onDismissError: state.dismissError,
                            onDismissStatus: state.dismissStatus,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                              child: SlideCanvas(
                                key: const Key('master-canvas'),
                                fitWarnings: 'master',
                                result: state.result,
                                zoomResetId: state.selectedSlideId ?? 'master',
                                selectedFrameId: state.selectedFrameId,
                                selectedFrameIds: state.selectedFrameIds,
                                selectedPart: state.selectedPart,
                                textDeleteEnabled:
                                    inspectorFocus(state) ==
                                    InspectorFocus.text,
                                onDeleteText: (id) async {
                                  await service.deleteFreeText(textId: id);
                                  if (context.mounted) {
                                    state.setStatus(
                                      AppLocalizations.of(context)
                                          .textDeletedUndoHint,
                                    );
                                  }
                                },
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
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            key: const Key('master-add-text'),
                            onPressed: state.busy
                                ? null
                                : () => service.addFreeText(),
                            icon: const Icon(Icons.text_fields, size: 16),
                            label: Text(AppLocalizations.of(context).addText),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _ExpandButton(
                          state: state,
                          onPressed: () => service.expandUsingLibrary(),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ExpandButton extends StatelessWidget {
  const _ExpandButton({required this.state, required this.onPressed});

  final AppState state;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final busy = state.busy;
    final enabled =
        !busy && state.hasOpenProject && state.totalLibraryImages >= 1;
    final String? reason = () {
      if (busy) return null;
      if (!state.hasOpenProject) return l10n.expandNeedsProject;
      if (state.totalLibraryImages < 1) return l10n.expandNeedsImages;
      return null;
    }();
    final noneIncludedCaption = enabled && state.includedLibraryImages.isEmpty
        ? l10n.expandNoneIncluded
        : null;
    return withDisabledReason(
      enabled: enabled,
      reason: reason,
      showCaption: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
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
          ),
          if (noneIncludedCaption != null) ...[
            const SizedBox(height: 6),
            Text(
              noneIncludedCaption,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
