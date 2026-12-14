import 'package:flutter/material.dart';

/// 作業領域の上に、高さ固定のメッセージ欄を1段取る。
///
/// メッセージの有無で下の画面は動かず、枠の設定にも重ならない。
class NoticeOverlay extends StatelessWidget {
  const NoticeOverlay({
    super.key,
    required this.status,
    required this.error,
    required this.busy,
    required this.child,
  });

  static const double rowHeight = 44;

  final String? status;
  final String? error;
  final bool busy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          key: const Key('notice-slot'),
          height: rowHeight,
          child: NoticeBar(status: status, error: error, busy: busy),
        ),
        Expanded(child: child),
      ],
    );
  }
}

/// 作業中や結果を、画面上部に短い帯で示す。
class NoticeBar extends StatelessWidget {
  const NoticeBar({
    super.key,
    required this.status,
    required this.error,
    required this.busy,
  });

  final String? status;
  final String? error;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isError = error != null;
    final message = isError ? error! : (status ?? '');
    if (message.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const Key('notice-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: isError
          ? scheme.errorContainer.withValues(alpha: 0.4)
          : scheme.primaryContainer.withValues(alpha: 0.5),
      child: Row(
        children: [
          if (busy)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            Icon(
              isError ? Icons.error_outline : Icons.info_outline,
              size: 16,
              color: isError ? scheme.error : scheme.primary,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              key: Key(isError ? 'notice-error' : 'notice-status'),
              style: TextStyle(
                color: isError
                    ? scheme.onErrorContainer
                    : scheme.onPrimaryContainer,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
