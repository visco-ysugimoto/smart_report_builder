import 'package:flutter/material.dart';
import 'package:smart_report_preview/theme/app_theme.dart';
import 'package:smart_report_preview/widgets/notice_bar.dart';

/// プリセットバー右隣の固定高さ通知スロット。
class WorkNoticeSlot extends StatelessWidget {
  const WorkNoticeSlot({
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
    return SizedBox(
      key: const Key('notice-slot'),
      height: AppDims.noticeSlotHeight,
      width: 280,
      child: NoticeBar(
        status: status,
        error: error,
        errorDetail: errorDetail,
        busy: busy,
        onDismissError: onDismissError,
        onDismissStatus: onDismissStatus,
      ),
    );
  }
}