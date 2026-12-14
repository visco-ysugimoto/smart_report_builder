import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/theme/app_theme.dart';

/// 全タブで共有するガイド開閉。閉じると作業領域が広がる。
final ValueNotifier<bool> workflowGuideExpanded = ValueNotifier(true);

/// 各タブ左側の「この画面でやること」ガイド。
class WorkflowGuide extends StatelessWidget {
  const WorkflowGuide({super.key, required this.step, this.onCollapse});

  final VoidCallback? onCollapse;

  final WorkflowStep step;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final content = _contentFor(l10n, step);
    final steps = [
      (WorkflowStep.start, l10n.stepStart),
      (WorkflowStep.documents, l10n.stepDocuments),
      (WorkflowStep.camera, l10n.stepCamera),
      (WorkflowStep.master, l10n.stepMaster),
      (WorkflowStep.expand, l10n.stepExpand),
    ];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.workflowGuideTitle,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.workflowGuideCollapse,
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      onCollapse ?? () => workflowGuideExpanded.value = false,
                  icon: const Icon(Icons.chevron_left),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              content.title,
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              content.summary,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                height: 1.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.workflowGuideChecklist,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (var i = 0; i < content.tips.length; i++) ...[
                    _TipRow(index: i + 1, text: content.tips[i]),
                    if (i < content.tips.length - 1) const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
            const Divider(height: 20),
            Text(
              l10n.workflowGuideFlow,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < steps.length; i++) ...[
              _FlowRow(
                number: '${i + 1}',
                label: steps[i].$2,
                active: steps[i].$1 == step,
                done: step.index > steps[i].$1.index,
              ),
              if (i < steps.length - 1) const SizedBox(height: 4),
            ],
          ],
        ),
      ),
    );
  }
}

class _CollapsedWorkflowGuide extends StatelessWidget {
  const _CollapsedWorkflowGuide({this.onExpand});

  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Tooltip(
        message: l10n.workflowGuideExpand,
        child: InkWell(
          onTap: onExpand ?? () => workflowGuideExpanded.value = true,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              children: [
                Icon(Icons.chevron_right, color: scheme.primary),
                const SizedBox(height: 8),
                Expanded(
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: Text(
                      l10n.workflowGuideTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TipRow extends StatelessWidget {
  const _TipRow({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '$index',
            style: TextStyle(
              fontSize: AppTheme.badgeSize,
              fontWeight: FontWeight.w700,
              color: scheme.onPrimaryContainer,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.4),
          ),
        ),
      ],
    );
  }
}

class _FlowRow extends StatelessWidget {
  const _FlowRow({
    required this.number,
    required this.label,
    required this.active,
    required this.done,
  });

  final String number;
  final String label;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = active
        ? scheme.primary
        : done
        ? scheme.onSurfaceVariant
        : scheme.outline;
    return Row(
      children: [
        SizedBox(
          width: 18,
          child: Text(
            number,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
        ),
        if (active)
          Icon(Icons.chevron_right, size: 16, color: scheme.primary)
        else if (done)
          Icon(Icons.check, size: 14, color: scheme.primary),
      ],
    );
  }
}

class _GuideContent {
  const _GuideContent({
    required this.title,
    required this.summary,
    required this.tips,
  });

  final String title;
  final String summary;
  final List<String> tips;
}

_GuideContent _contentFor(AppLocalizations l10n, WorkflowStep step) {
  switch (step) {
    case WorkflowStep.start:
      return _GuideContent(
        title: l10n.stepStart,
        summary: l10n.workflowStartSummary,
        tips: _tips(l10n.workflowStartTips),
      );
    case WorkflowStep.documents:
      return _GuideContent(
        title: l10n.stepDocuments,
        summary: l10n.workflowDocumentsSummary,
        tips: _tips(l10n.workflowDocumentsTips),
      );
    case WorkflowStep.camera:
      return _GuideContent(
        title: l10n.stepCamera,
        summary: l10n.workflowCameraSummary,
        tips: _tips(l10n.workflowCameraTips),
      );
    case WorkflowStep.master:
      return _GuideContent(
        title: l10n.stepMaster,
        summary: l10n.workflowMasterSummary,
        tips: _tips(l10n.workflowMasterTips),
      );
    case WorkflowStep.expand:
      return _GuideContent(
        title: l10n.stepExpand,
        summary: l10n.workflowExpandSummary,
        tips: _tips(l10n.workflowExpandTips),
      );
  }
}

List<String> _tips(String raw) => [
  for (final line in raw.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

/// ガイド列を含む画面共通の左右レイアウト。
class WorkflowPage extends StatelessWidget {
  const WorkflowPage({
    super.key,
    required this.step,
    required this.child,
    this.hideGuide = false,
  });

  final WorkflowStep step;
  final Widget child;

  /// 画像一覧をガイドの位置まで広げるとき、ガイド列を畳む。
  final bool hideGuide;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppDims.gutter),
      child: ValueListenableBuilder<bool>(
        valueListenable: workflowGuideExpanded,
        builder: (context, expanded, _) {
          final compact =
              MediaQuery.sizeOf(context).width < 1500 &&
              (step == WorkflowStep.master ||
                  step == WorkflowStep.expand ||
                  step == WorkflowStep.camera);
          final showGuide = expanded && !compact && !hideGuide;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!hideGuide)
                ClipRect(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    width: showGuide
                        ? AppDims.guideWidth
                        : AppDims.guideCollapsedWidth,
                    child: showGuide
                        ? WorkflowGuide(step: step)
                        : _CollapsedWorkflowGuide(
                            onExpand: compact
                                ? () => showDialog<void>(
                                    context: context,
                                    builder: (dialogContext) => Dialog(
                                      child: SizedBox(
                                        width: 350,
                                        height: 520,
                                        child: WorkflowGuide(
                                          step: step,
                                          onCollapse: () =>
                                              Navigator.pop(dialogContext),
                                        ),
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                  ),
                ),
              if (!hideGuide) const SizedBox(width: AppDims.gutter),
              Expanded(child: child),
            ],
          );
        },
      ),
    );
  }
}
