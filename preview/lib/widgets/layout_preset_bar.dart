import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/state/app_scope.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/preset_thumbnail.dart';

/// 中央上のプリセットチップ。選んだ瞬間に Python へ pick-layout を送る。
///
/// [forSlide] のときは、表示中のスライドだけ並びを変える。
/// 幅が足りないときはメニューに畳み、模式図で型を示す。
class LayoutPresetBar extends StatelessWidget {
  const LayoutPresetBar({super.key, this.forSlide = false});

  final bool forSlide;

  static const double _inlineMinWidth = 760;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.stateOf(context);
    final service = AppScope.serviceOf(context);
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final selectedPreset = forSlide
        ? (state.slidePreset(state.selectedSlideId) ?? state.currentPreset)
        : state.currentPreset;
    final presets = _presets(l10n);

    return SizedBox(
      height: AppDims.presetBarHeight,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final inline = constraints.maxWidth >= _inlineMinWidth;
            final title = forSlide ? l10n.thisSlideLayout : l10n.frameLayout;
            if (inline) {
              return Row(
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final preset in presets)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: _PresetChip(
                                key: Key('preset:${preset.id}'),
                                preset: preset,
                                selected: selectedPreset == preset.id,
                                enabled: !state.busy,
                                onSelected: () => service.pickLayout(
                                  preset: preset.id,
                                  slideId:
                                      forSlide ? state.selectedSlideId : null,
                                  perSlide: forSlide,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                MenuAnchor(
                  key: const Key('preset-picker'),
                  menuChildren: [
                    for (final preset in presets)
                      MenuItemButton(
                        key: Key('preset:${preset.id}'),
                        onPressed: state.busy
                            ? null
                            : () => service.pickLayout(
                                  preset: preset.id,
                                  slideId:
                                      forSlide ? state.selectedSlideId : null,
                                  perSlide: forSlide,
                                ),
                        child: Row(
                          children: [
                            PresetThumbnail(
                              presetId: preset.id,
                              selected: selectedPreset == preset.id,
                            ),
                            const SizedBox(width: 8),
                            Text(preset.label),
                            if (selectedPreset == preset.id) ...[
                              const Spacer(),
                              Icon(Icons.check, size: 18, color: scheme.primary),
                            ],
                          ],
                        ),
                      ),
                  ],
                  builder: (context, controller, child) {
                    final current = presets.firstWhere(
                      (p) => p.id == selectedPreset,
                      orElse: () => presets.first,
                    );
                    return FilledButton.tonal(
                      onPressed:
                          state.busy ? null : () => controller.open(),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(0, 36),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PresetThumbnail(
                            presetId: current.id,
                            selected: true,
                            size: 22,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              current.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down, size: 20),
                        ],
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static List<({String id, String label})> _presets(AppLocalizations l10n) => [
        (id: 'horizontal-1', label: l10n.presetSingle),
        (id: 'horizontal-2', label: l10n.presetHorizontal2),
        (id: 'horizontal-3', label: l10n.presetHorizontal3),
        (id: 'horizontal-4', label: l10n.presetHorizontal4),
        (id: 'vertical-2', label: l10n.presetVertical2),
        (id: 'vertical-3', label: l10n.presetVertical3),
        (id: 'grid-2x2', label: '2×2'),
        (id: 'grid-2x3', label: '2×3'),
        (id: 'grid-3x2', label: '3×2'),
        (id: 'grid-3x3', label: '3×3'),
        (id: 'overall-zoom', label: l10n.presetZoom),
      ];
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    super.key,
    required this.preset,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final ({String id, String label}) preset;
  final bool selected;
  final bool enabled;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.primaryContainer : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: enabled ? onSelected : null,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PresetThumbnail(
                presetId: preset.id,
                selected: selected,
                size: 22,
              ),
              const SizedBox(width: 4),
              Text(
                preset.label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}