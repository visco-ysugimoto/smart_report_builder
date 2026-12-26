import 'package:flutter/material.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';
import 'package:smart_report_preview/l10n/labels.dart';

/// テンプレート欄の直下に並べる `{name}` 挿入チップ。
class TokenChips extends StatelessWidget {
  const TokenChips({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.tokens,
    required this.onInserted,
    required this.l10n,
    this.appendIfNoSelection = false,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final List<String> tokens;
  final VoidCallback onInserted;
  final AppLocalizations l10n;
  final bool appendIfNoSelection;

  static bool isComposing(TextEditingController controller) {
    final range = controller.value.composing;
    return range.isValid && !range.isCollapsed;
  }

  void _insert(String name) {
    if (isComposing(controller)) return;
    final token = '{$name}';
    final value = controller.value;
    final append = appendIfNoSelection && !value.selection.isValid;
    final start = append
        ? value.text.length
        : value.selection.start.clamp(0, value.text.length);
    final end = append
        ? value.text.length
        : value.selection.end.clamp(0, value.text.length);
    final next = value.text.replaceRange(start, end, token);
    final cursor = start + token.length;
    controller.value = value.copyWith(
      text: next,
      selection: TextSelection.collapsed(offset: cursor),
      composing: TextRange.empty,
    );
    onInserted();
    focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final tips = tokenHelpByName(l10n);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 2),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final name in tokens)
            Tooltip(
              message: tips[name] ?? '{$name}',
              child: ActionChip(
                key: Key('token-chip:$name'),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                label: Text(
                  '{$name}',
                  style: TextStyle(
                    fontSize: AppTheme.badgeSize,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                onPressed: () => _insert(name),
              ),
            ),
        ],
      ),
    );
  }
}

/// `findingTokenHelp` の各行から記号ごとの説明を取り出す。
Map<String, String> tokenHelpByName(AppLocalizations l10n) {
  final map = <String, String>{};
  for (final line in findingTokenHelpText(l10n).split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final match = RegExp(r'^\{([^}]+)\}').firstMatch(trimmed);
    if (match != null) {
      map[match.group(1)!] = trimmed;
    }
  }
  return map;
}

const titleTemplateTokens = ['page', 'index', 'n', 'group', 'task', 'comment'];

const captionTemplateTokens = ['page', 'index', 'n', 'comment', 'file'];
