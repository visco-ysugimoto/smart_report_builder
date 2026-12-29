import 'dart:io';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/app_shortcuts.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/roi_persist.dart'
    show parseReportPages, pickPptxSavePath;
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/layout_preset_bar.dart';
import 'package:smart_report_preview/widgets/export_issue_list.dart';
import 'package:smart_report_preview/widgets/work_notice_slot.dart';
import 'package:smart_report_preview/widgets/slide_canvas.dart';
import 'package:smart_report_preview/widgets/slide_inspector.dart';
import 'package:smart_report_preview/widgets/source_tray.dart';
import 'package:smart_report_preview/widgets/thumbnail_strip.dart';
import 'package:smart_report_preview/widgets/zoom_gallery.dart';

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
    final compact = MediaQuery.sizeOf(context).width < 1500;
    final l10n = AppLocalizations.of(context);
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.pageUp): ExpandPrevSlideIntent(),
        SingleActivator(LogicalKeyboardKey.pageDown): ExpandNextSlideIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          ExpandPrevSlideIntent: CallbackAction<ExpandPrevSlideIntent>(
            onInvoke: (_) {
              if (state.slideCount <= 1 ||
                  state.busy ||
                  isTextEditingFocused()) {
                return null;
              }
              final json = state.projectJson;
              if (json == null) return null;
              final pages = parseReportPages(json).pages;
              final current = state.selectedSlideId ?? pages.first.id;
              final index = pages.indexWhere((p) => p.id == current);
              if (index <= 0) return null;
              unawaited(service.activateSlide(pages[index - 1].id));
              return null;
            },
          ),
          ExpandNextSlideIntent: CallbackAction<ExpandNextSlideIntent>(
            onInvoke: (_) {
              if (state.slideCount <= 1 ||
                  state.busy ||
                  isTextEditingFocused()) {
                return null;
              }
              final json = state.projectJson;
              if (json == null) return null;
              final pages = parseReportPages(json).pages;
              final current = state.selectedSlideId ?? pages.first.id;
              final index = pages.indexWhere((p) => p.id == current);
              if (index < 0 || index >= pages.length - 1) return null;
              unawaited(service.activateSlide(pages[index + 1].id));
              return null;
            },
          ),
        },
        child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TopBar(
          slideCount: state.slideCount,
          busy: state.busy,
          statusMessage: state.statusMessage,
          onBack: () => service.returnToMaster(),
          onReExpand: () async {
            final labels = AppLocalizations.of(context);
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(labels.reexpand),
                content: Text(labels.reexpandKeepConfirm(state.slideCount)),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text(labels.cancel),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(labels.reexpandRebuildAll),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(labels.reexpand),
                  ),
                ],
              ),
            );
            if (confirmed == null) return;
            final preserve = confirmed;
            final preview = await service.previewReexpand(
              preserveExisting: preserve,
            );
            if (preview == null || !context.mounted) return;
            final reset = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => _ReexpandReview(
                preserve: preserve,
                slideCount: state.slideCount,
                initial: preview,
                loadPreview: (resetManual) => service.previewReexpand(
                  preserveExisting: preserve,
                  resetManual: resetManual,
                ),
              ),
            );
            if (reset != null) {
              await service.expandUsingLibrary(
                preserveExisting: preserve,
                resetManual: reset,
              );
            }
          },
          onExport: () async {
            if (!await _reviewExport(context, service) || !context.mounted)
              return;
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
        Expanded(
          child: ImageTrayLayout(
            step: WorkflowStep.expand,
            scope: 'expand',
            trayKey: const Key('expand-source-tray'),
            noticeStatus: state.statusMessage,
            noticeError: state.errorMessage,
            noticeErrorDetail: state.errorDetail,
            noticeBusy: state.busy,
            onDismissNoticeError: state.dismissError,
            onDismissNoticeStatus: state.dismissStatus,
            beside: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: compact ? 140 : AppDims.timelineWidth,
                  child: ThumbnailStrip(),
                ),
                const SizedBox(width: AppDims.gutter),
                Expanded(
                  child: Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Expanded(
                            child: LayoutPresetBar(forSlide: true),
                          ),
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
                                key: const Key('expand-canvas'),
                                fitWarnings: 'expand',
                                result: state.result,
                                zoomResetId: state.selectedSlideId,
                                selectedFrameId: state.selectedFrameId,
                                selectedFrameIds: state.selectedFrameIds,
                                selectedPart: state.selectedPart,
                                textDeleteEnabled:
                                    inspectorFocus(state) ==
                                    InspectorFocus.text,
                                onDeleteText: (id) async {
                                  await service.deleteFreeText(
                                    textId: id,
                                    slideId: state.selectedSlideId,
                                  );
                                  state.setStatus(l10n.textDeletedUndoHint);
                                },
                                onSelectFrame: state.selectFrame,
                                onDropLibraryImage: (frameId, image) async {
                                  await service.assignLibraryImage(
                                    frameId: frameId,
                                    image: image,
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
                                onCaptionHeight: (textId, height) async {
                                  await service.setCaptionHeight(
                                    height,
                                    slideId: state.selectedSlideId,
                                  );
                                },
                                onMoveText:
                                    (textId, x, y, width, height) async {
                                      await service.moveFreeText(
                                        textId: textId,
                                        x: x,
                                        y: y,
                                        width: width,
                                        height: height,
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
                  SizedBox(
                    width: compact ? 260 : AppDims.rightPaneWidth,
                    child: SlideInspector(),
                  ),
                ],
              ),
          ),
        ),
      ],
        ),
      ),
    );
  }

  Future<bool> _reviewExport(
    BuildContext context,
    ReportService service,
  ) async {
    final issues = await service.checkExport();
    if (issues == null || !context.mounted) return false;
    if (issues.isEmpty) return true;
    final l10n = AppLocalizations.of(context);
    final blocked = issues.any((issue) => issue['code'] == 'missing_asset');
    final state = AppScope.stateOf(context);
    final pages = parseReportPages(state.projectJson!).pages;
    Map<String, dynamic>? selected;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.issueCount(issues.length)),
        content: SizedBox(
          width: 480,
          child: ExportIssueList(
            issues: [
              for (final raw in issues) ExportIssue.fromJson(raw),
            ],
            onSelect: (issue) {
              selected = issue.toJson();
              Navigator.pop(dialogContext, false);
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.close),
          ),
          if (!blocked)
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.exportWithWarnings),
            ),
        ],
      ),
    );
    final issue = selected;
    if (issue != null && context.mounted) {
      final page = issue['page'];
      if (page is int && page > 0 && page <= pages.length) {
        final id = pages[page - 1].id;
        if (pages.length > 1) await service.activateSlide(id);
        if (context.mounted &&
            (pages.length == 1 || state.selectedSlideId == id)) {
          state.selectFrame(issue['elementId'] as String?);
        }
      }
    }
    return confirmed == true;
  }

  Future<String?> _pickSavePath(
    BuildContext context,
    String initialPath,
  ) async {
    final existing = _usableFile(initialPath);
    if (existing == null) return pickPptxSavePath(initialPath);
    final update = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext);
        return AlertDialog(
          title: Text(l10n.exportTitle),
          content: SelectableText(existing),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(l10n.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l10n.saveAsEllipsis),
            ),
            FilledButton(
              key: const Key('export-confirm'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.updateThisFile),
            ),
          ],
        );
      },
    );
    if (update == null) return null;
    if (update) return existing;
    return pickPptxSavePath(initialPath);
  }
}

/// 再展開の確認。失われる手修正と、画像についていくページを出す。
///
/// 閉じたときの値は、適用しないとき null、適用するとき「手修正もリセットするか」。
class _ReexpandReview extends StatefulWidget {
  const _ReexpandReview({
    required this.preserve,
    required this.slideCount,
    required this.initial,
    required this.loadPreview,
  });

  final bool preserve;
  final int slideCount;
  final Map<String, dynamic> initial;
  final Future<Map<String, dynamic>?> Function(bool resetManual) loadPreview;

  @override
  State<_ReexpandReview> createState() => _ReexpandReviewState();
}

class _ReexpandReviewState extends State<_ReexpandReview> {
  late Map<String, dynamic> _preview = widget.initial;
  bool _reset = false;
  bool _loading = false;

  Future<void> _toggleReset(bool value) async {
    setState(() {
      _reset = value;
      _loading = true;
    });
    final next = await widget.loadPreview(value);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (next != null) _preview = next;
    });
  }

  static String _kind(String kind, AppLocalizations l10n) {
    switch (kind) {
      case 'title':
        return l10n.kindTitle;
      case 'caption':
        return l10n.kindFinding;
      case 'heading':
        return l10n.kindHeading;
      case 'roi':
        return l10n.kindZoomRegion;
      case 'layout':
        return l10n.kindPageLayout;
      default:
        return kind;
    }
  }

  static String _excerpt(String text) {
    final line = text.replaceAll('\n', ' ').trim();
    return line.length <= 40 ? line : '${line.substring(0, 40)}…';
  }

  @override
  Widget build(BuildContext context) {
    final labels = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final preview = _preview;
    final pages = (preview['changed'] as List? ?? const []).join(', ');
    final lost = (preview['lost'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final moved = (preview['moved'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final retitled = preview['retitled'] is int
        ? preview['retitled'] as int
        : 0;
    final manual = preview['manual'] is int ? preview['manual'] as int : 0;
    final displaced = (preview['displaced'] as List? ?? const [])
        .whereType<Map>()
        .toList();
        final addedPages = '${preview['added'] ?? pages}';
    final totalPages = '${preview['total']}';
    final deletedPages = '${preview['deleted']}';
    final summary = widget.preserve
        ? labels.reexpandKeepSummary(widget.slideCount, addedPages, totalPages)
        : labels.reexpandResetSummary(
            pages.isEmpty ? labels.reexpandNone : pages,
            deletedPages,
            totalPages,
          );
final heading = theme.textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return AlertDialog(
      title: Text(labels.reexpand),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(summary),
              if (!widget.preserve) ...[
                const SizedBox(height: 12),
                if (retitled > 0)
                  Text(labels.reexpandRetitlePages(retitled)),
                if (manual > 0)
                  Text(
                    labels.reexpandManualPages(manual),
                    key: const Key('reexpand-manual-count'),
                  ),
                if (displaced.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    labels.reexpandDisplacedHeading,
                    style: heading,
                  ),
                  for (final item in displaced)
                    Text('　P. ${item['page']}  ${item['name'] ?? ''}'),
                ],
                if (moved.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    labels.reexpandMovedHeading,
                    style: heading,
                  ),
                  for (final item in moved)
                    Text(
                      labels.reexpandMovedItem('${item['from']}', '${item['to']}'),
                    ),
                ],
                const SizedBox(height: 8),
                if (lost.isEmpty)
                  Text(
                    labels.reexpandAllKept,
                    key: const Key('reexpand-nothing-lost'),
                  )
                else ...[
                  Text(
                    labels.reexpandLostCount(lost.length),
                    style: heading?.copyWith(color: theme.colorScheme.error),
                  ),
                  for (final item in lost)
                    Text(
                      '　P. ${item['page']}  ${_kind('${item['kind']}', labels)}'
                      '${'${item['text'] ?? ''}'.trim().isEmpty ? '' : '「${_excerpt('${item['text']}')}」'}',
                    ),
                ],
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const Key('reexpand-reset-manual'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _reset,
                  onChanged: _loading
                      ? null
                      : (value) => _toggleReset(value ?? false),
                  title: Text(labels.reexpandResetManual),
                ),
                if (_loading) const LinearProgressIndicator(),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(labels.cancel),
        ),
        FilledButton(
          onPressed: _loading ? null : () => Navigator.pop(context, _reset),
          child: Text(labels.reexpand),
        ),
      ],
    );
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
        color: scheme.surface,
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
            key: const Key('expand-zoom-gallery'),
            onPressed: busy ? null : () => showZoomGallery(context),
            icon: const Icon(Icons.crop_free, size: 16),
            label: Text(l10n.zoomRegionsTitle),
          ),
          const SizedBox(width: 8),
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
