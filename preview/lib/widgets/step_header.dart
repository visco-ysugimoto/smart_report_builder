import 'package:flutter/material.dart';
import 'package:smart_report_preview/roi_persist.dart' show reportSession;
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/state/app_state.dart';
import 'package:smart_report_preview/state/report_service.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/settings_dialog.dart';

Future<bool> confirmUnsavedEdits(BuildContext context) async {
  final state = AppScope.stateOf(context);
  if (state.busy || ModalRoute.of(context)?.isCurrent == false) return false;
  if (!state.hasOpenProject || (!reportSession.dirty && !state.hasPendingSlideEdit)) return true;
  final service = AppScope.serviceOf(context);
  final l10n = AppLocalizations.of(context);
  final save = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(l10n.unsavedEditsTitle),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(l10n.cancel)),
        TextButton(onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(l10n.discardAndContinue)),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(l10n.save)),
      ],
    ),
  );
  if (save == null) return false;
  if (!save) return true;
  await service.save();
  return state.errorMessage == null && !reportSession.dirty && !state.hasPendingSlideEdit;
}

/// 画面上部の 5 ステップ進捗バー + タイトル + 右端のアクション。
class StepHeader extends StatelessWidget {
  const StepHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dirty = reportSession.dirty || state.hasPendingSlideEdit;
    final narrow = MediaQuery.sizeOf(context).width < 1100;
    return Container(
      height: AppDims.stepHeaderHeight,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.auto_awesome_mosaic,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Smart Report Builder',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(width: 32),
          Expanded(child: _StepIndicator(step: state.step)),
          if (state.step != WorkflowStep.expand) ...[
            const SizedBox(width: 8),
            Tooltip(
              message: l10n.stepSkipHint,
              child: OutlinedButton.icon(
                key: const Key('header-skip'),
                onPressed: state.busy ? null : state.skipForward,
                icon: const Icon(Icons.skip_next, size: 16),
                label: Text(l10n.stepSkip),
              ),
            ),
          ],
          const SizedBox(width: 16),
          if (state.hasOpenProject) ...[
            IconButton(
              key: const Key('header-undo'),
              tooltip: l10n.undoTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: state.busy || (!state.canUndo && !state.hasPendingSlideEdit)
                  ? null
                  : () => service.undo(),
              icon: const Icon(Icons.undo, size: 20),
            ),
            IconButton(
              key: const Key('header-redo'),
              tooltip: l10n.redoTooltip,
              visualDensity: VisualDensity.compact,
              onPressed: state.busy || !state.canRedo
                  ? null
                  : () => service.redo(),
              icon: const Icon(Icons.redo, size: 20),
            ),
            const SizedBox(width: 4),
            if (state.step != WorkflowStep.start)
              OutlinedButton.icon(
                key: const Key('header-close-project'),
                onPressed: state.busy
                    ? null
                    : () async {
                        if (!await confirmUnsavedEdits(context)) return;
                        reportSession.close();
                        state.closeProject();
                      },
                icon: const Icon(Icons.close, size: 16),
                label: Text(l10n.close),
              ),
            const SizedBox(width: 8),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.centerRight,
              child: dirty
                  ? (narrow
                        ? Tooltip(
                            message: l10n.unsavedChanges,
                            child: Icon(
                              Icons.circle,
                              size: 8,
                              color: scheme.tertiary,
                            ),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.circle,
                                size: 8,
                                color: scheme.tertiary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                l10n.unsavedChanges,
                                key: const Key('header-dirty-label'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.tertiary,
                                ),
                              ),
                            ],
                          ))
                  : const SizedBox.shrink(),
            ),
            if (dirty) const SizedBox(width: 8),
            Tooltip(
              message: l10n.saveTooltip,
              child: FilledButton.icon(
                key: const Key('header-save'),
                onPressed: state.busy ? null : () => service.save(),
                icon: Icon(
                  dirty ? Icons.save_as_outlined : Icons.save,
                  size: 16,
                ),
                label: Text(l10n.save),
              ),
            ),
          ],
          const SizedBox(width: 8),
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                key: const Key('header-settings'),
                tooltip: state.svgListHasUpdates
                    ? l10n.settingsSvgUpdateBadge
                    : l10n.settingsTooltip,
                visualDensity: VisualDensity.compact,
                onPressed: () => showReportSettingsDialog(context),
                icon: const Icon(Icons.settings_outlined, size: 20),
              ),
              if (state.svgListHasUpdates)
                Positioned(
                  right: 6,
                  top: 6,
                  child: IgnorePointer(
                    child: Container(
                      key: const Key('header-settings-update-badge'),
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: scheme.error,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          _LanguageButton(l10n: l10n),
        ],
      ),
    );
  }
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.step});

  final WorkflowStep step;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final steps = [
      (WorkflowStep.start, '1', l10n.stepStart),
      (WorkflowStep.documents, '2', l10n.stepDocuments),
      (WorkflowStep.camera, '3', l10n.stepCamera),
      (WorkflowStep.master, '4', l10n.stepMaster),
      (WorkflowStep.expand, '5', l10n.stepExpand),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final compactLabels = constraints.maxWidth < 560;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < steps.length; i++) ...[
              Flexible(
                child: _StepDot(
                  workflowStep: steps[i].$1,
                  number: steps[i].$2,
                  label: steps[i].$3,
                  active: steps[i].$1 == step,
                  completed: step.index > steps[i].$1.index,
                  enabled: state.canOpen(steps[i].$1),
                  showLabel: !compactLabels || steps[i].$1 == step,
                  onTap: () => _openStep(service, state, steps[i].$1),
                ),
              ),
              if (i < steps.length - 1)
                Container(
                  width: 16,
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
            ],
          ],
        );
      },
    );
  }
}

Future<void> _openStep(
  ReportService service,
  AppState state,
  WorkflowStep step,
) async {
  if (!state.canOpen(step) || state.busy) return;
  if (step == WorkflowStep.master &&
      !state.hasOpenProject &&
      state.evaluationCase != null) {
    await service.openEvaluationEditor();
    return;
  }
  state.setStep(step);
}

String _stepTooltip(
  AppLocalizations l10n,
  WorkflowStep workflowStep,
  bool enabled,
  String label,
) {
  if (enabled) return label;
  return switch (workflowStep) {
    WorkflowStep.documents => l10n.stepLockedDocuments,
    WorkflowStep.camera => l10n.stepLockedCamera,
    WorkflowStep.master => l10n.stepLockedMaster,
    WorkflowStep.expand => l10n.stepLockedExpand,
    WorkflowStep.start => label,
  };
}

class _StepDot extends StatelessWidget {
  const _StepDot({
    required this.workflowStep,
    required this.number,
    required this.label,
    required this.active,
    required this.completed,
    required this.enabled,
    required this.showLabel,
    required this.onTap,
  });

  final WorkflowStep workflowStep;
  final String number;
  final String label;
  final bool active;
  final bool completed;
  final bool enabled;
  final bool showLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final fill = active
        ? scheme.primary
        : completed
        ? scheme.primaryContainer
        : scheme.surface;
    final border = active || completed ? scheme.primary : scheme.outlineVariant;
    final numberColor = active
        ? Colors.white
        : completed
        ? scheme.primary
        : scheme.onSurfaceVariant;
    final tooltip = _stepTooltip(l10n, workflowStep, enabled, label);
    final a11yLabel = '$number $label';
    final dot = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: fill,
            shape: BoxShape.circle,
            border: Border.all(color: border, width: 1.5),
          ),
          alignment: Alignment.center,
          child: completed && !active
              ? Icon(Icons.check, size: 14, color: numberColor)
              : Text(
                  number,
                  style: TextStyle(
                    color: numberColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
        ),
        if (showLabel) ...[
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? scheme.primary : scheme.onSurfaceVariant,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ],
    );
    return Semantics(
      button: true,
      selected: active,
      enabled: enabled,
      label: a11yLabel,
      child: Tooltip(
        message: tooltip,
        child: Opacity(
          opacity: enabled || active ? 1 : 0.45,
          child: InkWell(
            key: Key('step-$label'),
            onTap: enabled ? onTap : null,
            child: dot,
          ),
        ),
      ),
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final code = Localizations.localeOf(context).languageCode;
    return PopupMenuButton<String>(
      key: const Key('header-language'),
      tooltip: l10n.language,
      initialValue: code,
      onSelected: AppLocale.instance.use,
      itemBuilder: (context) => [
        PopupMenuItem(value: 'ja', child: Text(l10n.languageJapanese)),
        PopupMenuItem(value: 'en', child: Text(l10n.languageEnglish)),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Text(
          code == 'en' ? l10n.languageEnglish : l10n.languageJapanese,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}