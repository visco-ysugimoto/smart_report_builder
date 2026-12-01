import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_locale.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

AppLocalizations get _l => AppLocale.current;

/// `#RRGGBB` または `none` を Color に変換する。不正値は null。
Color? parseHexColor(String? value) {
  if (value == null || value.isEmpty || value.toLowerCase() == 'none') {
    return null;
  }
  final hex = value.startsWith('#') ? value.substring(1) : value;
  if (hex.length != 6) return null;
  final parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return null;
  return Color(0xFF000000 | parsed);
}

String normalizeHexColor(String value, {required String fallback}) {
  if (value.toLowerCase() == 'none') return 'none';
  final hex = value.startsWith('#') ? value.substring(1) : value;
  if (hex.length != 6 || int.tryParse(hex, radix: 16) == null) {
    return fallback;
  }
  return '#${hex.toUpperCase()}';
}

/// 枠線・文字色・拡大枠色の共通ドロップダウン（色見本付き）。
class ColorChoiceField extends StatelessWidget {
  const ColorChoiceField({
    super.key,
    required this.fieldKey,
    required this.value,
    required this.onChanged,
    this.allowNone = false,
    this.fallback = '#000000',
  });

  final Key fieldKey;
  final String value;
  final ValueChanged<String> onChanged;
  final bool allowNone;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final choices = <(String, String)>[
      if (allowNone) ('none', _l.borderNone),
      ('#000000', _l.borderBlack),
      ('#666666', _l.borderGray),
      ('#FF0000', _l.borderRed),
      ('#2F6BFF', _l.borderBlue),
      ('#2E7D32', _l.borderGreen),
      ('#EF6C00', _l.borderOrange),
      ('#6A1B9A', _l.borderPurple),
    ];
    final normalized = normalizeHexColor(
      value,
      fallback: allowNone ? 'none' : fallback,
    );
    final selected = choices.any((item) => item.$1 == normalized)
        ? normalized
        : (allowNone ? 'none' : fallback);
    return DropdownButtonFormField<String>(
      key: fieldKey,
      initialValue: selected,
      decoration: const InputDecoration(isDense: true),
      items: [
        for (final item in choices)
          DropdownMenuItem(
            value: item.$1,
            child: Row(
              children: [
                if (item.$1 != 'none')
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: parseHexColor(item.$1),
                      border: Border.all(color: Colors.black26),
                    ),
                  )
                else
                  const SizedBox(width: 20),
                Text(item.$2),
              ],
            ),
          ),
      ],
      onChanged: (next) {
        if (next != null && next != selected) onChanged(next);
      },
    );
  }
}
