import 'package:flutter/material.dart';
import 'package:smart_report_preview/widgets/notice_banner.dart';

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
    this.errorDetail,
    this.onDismissError,
    this.onDismissStatus,
  });

  static const double rowHeight = 44;

  final String? status;
  final String? error;
  final String? errorDetail;
  final bool busy;
  final Widget child;
  final VoidCallback? onDismissError;
  final VoidCallback? onDismissStatus;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          key: const Key('notice-slot'),
          height: rowHeight,
          child: NoticeBar(
            status: status,
            error: error,
            errorDetail: errorDetail,
            busy: busy,
            onDismissError: onDismissError,
            onDismissStatus: onDismissStatus,
          ),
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
    this.errorDetail,
    this.onDismissError,
    this.onDismissStatus,
  });

  final String? status;
  final String? error;
  final String? errorDetail;
  final bool busy;
  final VoidCallback? onDismissError;
  final VoidCallback? onDismissStatus;

  @override
  Widget build(BuildContext context) {
    final isError = error != null && error!.isNotEmpty;
    final hasStatus = status != null && status!.isNotEmpty;
    if (!isError && !hasStatus) return const SizedBox.shrink();

    if (isError) {
      return NoticeBanner(
        key: const Key('notice-bar'),
        kind: NoticeKind.error,
        message: error!,
        detail: errorDetail,
        messageKey: const Key('notice-error'),
        onDismiss: onDismissError,
        dense: true,
      );
    }

    final kind = busy ? NoticeKind.info : NoticeKind.success;
    return NoticeBanner(
      key: const Key('notice-bar'),
      kind: kind,
      message: status!,
      messageKey: const Key('notice-status'),
      onDismiss: onDismissStatus,
      autoDismiss: busy ? null : const Duration(seconds: 6),
      leadingBusy: busy,
      dense: true,
    );
  }
}
