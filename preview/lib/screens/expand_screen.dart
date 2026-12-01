import 'dart:io';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/layout_preset_bar.dart';
import 'package:smart_report_preview/widgets/notice_bar.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';
import 'package:smart_report_preview/widgets/thumbnail_strip.dart';
import 'package:smart_report_preview/widgets/workflow_guide.dart';

/// PPTX 出力の初期パス。表紙を書いた評価レポートがあれば、そのファイルへ書く。
String defaultExportPath({
  String? evaluationReport,
  String? evaluationDirectory,
  String? projectDirectory,
}) {
  final report = _usableFile(evaluationReport);
  if (report != null) return report;
  final folder =
      _usableDirectory(evaluationDirectory) ??
      _usableDirectory(projectDirectory);
  if (folder == null) return 'report.pptx';
  return '$folder${Platform.pathSeparator}report_export.pptx';
}

String? _usableFile(String? path) {
  if (path == null || path.trim().isEmpty) return null;
  final file = File(path.trim());
  if (!file.existsSync()) return null;
  return file.path;
}

String? _usableDirectory(String? path) {
  if (path == null || path.trim().isEmpty) return null;
  final directory = Directory(path.trim());
  if (!directory.existsSync()) return null;
  return directory.path;
}

/// Step 3: 展開後のスライドをタイムラインで確認し、個別に並びと画像を調整する画面。
class ExpandScreen extends StatelessWidget {
  const ExpandScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          slideCount: state.slideCount,
          busy: state.busy,
          statusMessage: state.statusMessage,
          onBack: () => service.returnToMaster(),
          onReExpand: () => service.expandUsingLibrary(),
          onExport: () async {
            final path = await _pickSavePath(
              context,
              defaultExportPath(
                evaluationReport: state.evaluationReportPath,
                evaluationDirectory: state.evaluationDirectory,
                projectDirectory: state.projectDirectory,
              ),
            );
            if (path == null) return;
            await service.exportPptx(path);
          },
        ),
        if (state.statusMessage != null || state.errorMessage != null)
          NoticeBar(
            status: state.statusMessage,
            error: state.errorMessage,
            busy: state.busy,
          ),
        Expanded(
          child: WorkflowPage(
            step: WorkflowStep.expand,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(
                  width: AppDims.sidebarWidth,
                  child: SourceTray(
                    key: Key('expand-source-tray'),
                    scope: 'expand',
                  ),
                ),
                const SizedBox(width: AppDims.gutter),
                const SizedBox(
                  width: AppDims.timelineWidth,
                  child: ThumbnailStrip(),
                ),
                const SizedBox(width: AppDims.gutter),
                Expanded(
                  child: Column(
                    children: [
                      const LayoutPresetBar(forSlide: true),
                      const SizedBox(height: 12),
                      Expanded(
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: SlideCanvas(
                              key: const Key('expand-canvas'),
                              result: state.result,
                              selectedFrameId: state.selectedFrameId,
                              onSelectFrame: state.selectFrame,
                              onDropLibraryImage: (frameId, image) async {
                                await service.assignLibraryImage(
                                  frameId: frameId,
                                  image: image,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onRoleChange: (frameId, role) async {
                                await service.pickRole(
                                  frameId: frameId,
                                  role: role,
                                );
                              },
                              onZoomSource: (zoomFrameId, sourceFrameId) async {
                                await service.linkZoomSource(
                                  zoomFrameId: zoomFrameId,
                                  sourceFrameId: sourceFrameId,
                                  slideId: state.selectedSlideId,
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
                                      slideId: state.selectedSlideId,
                                    );
                                  },
                              onHeading: (frameId, text) async {
                                await service.setHeading(
                                  frameId: frameId,
                                  text: text,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onHeadingPlace: (frameId, place) async {
                                await service.setHeadingPlace(
                                  frameId: frameId,
                                  place: place,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onHeadingSize: (frameId, size) async {
                                await service.setHeadingSize(
                                  frameId: frameId,
                                  size: size,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onTextSize: (textId, size) async {
                                await service.setTextSize(
                                  textId: textId,
                                  size: size,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onCaptionHeight: (textId, height) async {
                                await service.setCaptionHeight(
                                  height,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onMoveText: (textId, x, y, width, height) async {
                                await service.moveFreeText(
                                  textId: textId,
                                  x: x,
                                  y: y,
                                  width: width,
                                  height: height,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onTextBody: (textId, text) async {
                                await service.setFreeText(
                                  textId: textId,
                                  text: text,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onTextBorder: (textId, color) async {
                                await service.setTextBorder(
                                  textId: textId,
                                  color: color,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onTextColor: (textId, color) async {
                                await service.setTextColor(
                                  textId: textId,
                                  color: color,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onZoomColor: (zoomFrameId, color) async {
                                await service.setZoomColor(
                                  zoomFrameId: zoomFrameId,
                                  color: color,
                                  slideId: state.selectedSlideId,
                                );
                              },
                              onDeleteText: (textId) async {
                                await service.deleteFreeText(
                                  textId: textId,
                                  slideId: state.selectedSlideId,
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
                                      slideId: state.selectedSlideId,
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
                const SizedBox(
                  width: AppDims.rightPaneWidth,
                  child: SlideInspector(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<String?> _pickSavePath(BuildContext context, String initialPath) async {
    final controller = TextEditingController(text: initialPath);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext);
        return AlertDialog(
          title: Text(l10n.exportTitle),
          content: TextField(
            key: const Key('export-path'),
            controller: controller,
            decoration: InputDecoration(labelText: l10n.exportPath),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              key: const Key('export-confirm'),
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: Text(l10n.exportAction),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (result == null || result.isEmpty) return null;
    return result;
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.slideCount,
    required this.busy,
    required this.statusMessage,
    required this.onBack,
    required this.onReExpand,
    required this.onExport,
  });

  final int slideCount;
  final bool busy;
  final String? statusMessage;
  final VoidCallback onBack;
  final Future<void> Function() onReExpand;
  final Future<void> Function() onExport;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final exporting =
        busy &&
        (statusMessage == l10n.exportingPptx || statusMessage == l10n.saving);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          OutlinedButton.icon(
            key: const Key('expand-back'),
            onPressed: busy ? null : onBack,
            icon: const Icon(Icons.arrow_back, size: 16),
            label: Text(l10n.editFirstSlide),
          ),
          const SizedBox(width: 16),
          Text(
            l10n.slideCountLabel(slideCount),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          OutlinedButton.icon(
            key: const Key('expand-reexpand'),
            onPressed: busy ? null : () => onReExpand(),
            icon: const Icon(Icons.refresh, size: 16),
            label: Text(l10n.reexpand),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const Key('expand-export'),
            onPressed: busy ? null : () => onExport(),
            icon: exporting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onPrimary,
                    ),
                  )
                : const Icon(Icons.download, size: 16),
            label: Text(
              exporting
                  ? (statusMessage ?? l10n.exportingPptx)
                  : l10n.saveAsPptx,
            ),
          ),
        ],
      ),
    );
  }
}
