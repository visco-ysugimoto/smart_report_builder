import 'package:flutter/material.dart';

/// 無効ボタンに理由を添える。既定は Tooltip。展開ボタンなどは [showCaption]。
Widget withDisabledReason({
  required bool enabled,
  required String? reason,
  required Widget child,
  bool showCaption = false,
}) {
  if (enabled || reason == null || reason.isEmpty) {
    return child;
  }
  if (!showCaption) {
    return Tooltip(message: reason, child: child);
  }
  return Builder(
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          child,
          const SizedBox(height: 6),
          Text(
            reason,
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      );
    },
  );
}
