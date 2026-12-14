import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

enum NoticeKind { info, success, warning, error }

/// 画面共通の通知帯。成功・情報は自動消去、エラーは × まで残す。
class NoticeBanner extends StatefulWidget {
  const NoticeBanner({
    super.key,
    required this.kind,
    required this.message,
    this.detail,
    this.onDismiss,
    this.autoDismiss,
    this.messageKey,
    this.dense = false,
    this.leadingBusy = false,
  });

  final NoticeKind kind;
  final String message;
  final String? detail;
  final VoidCallback? onDismiss;
  final Duration? autoDismiss;

  /// 本文に付ける Key（例: `start-error`, `notice-error`）。
  final Key? messageKey;
  final bool dense;
  final bool leadingBusy;

  @override
  State<NoticeBanner> createState() => _NoticeBannerState();
}

class _NoticeBannerState extends State<NoticeBanner> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _scheduleAutoDismiss();
  }

  @override
  void didUpdateWidget(covariant NoticeBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.message != widget.message ||
        oldWidget.kind != widget.kind ||
        oldWidget.autoDismiss != widget.autoDismiss ||
        oldWidget.onDismiss != widget.onDismiss) {
      _timer?.cancel();
      _scheduleAutoDismiss();
    }
  }

  void _scheduleAutoDismiss() {
    if (widget.kind == NoticeKind.error) return;
    final duration = widget.autoDismiss;
    final onDismiss = widget.onDismiss;
    if (duration == null || onDismiss == null) return;
    _timer = Timer(duration, onDismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final colors = _colors(scheme);
    final icon = switch (widget.kind) {
      NoticeKind.info => Icons.info_outline,
      NoticeKind.success => Icons.check_circle_outline,
      NoticeKind.warning => Icons.warning_amber_outlined,
      NoticeKind.error => Icons.error_outline,
    };
    final pad = widget.dense
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
        : const EdgeInsets.symmetric(horizontal: 12, vertical: 10);

    return Material(
      color: colors.background,
      borderRadius: widget.dense ? null : BorderRadius.circular(10),
      child: Padding(
        padding: pad,
        child: Row(
          children: [
            if (widget.leadingBusy)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.foreground,
                ),
              )
            else
              Icon(icon, size: 16, color: colors.icon),
            const SizedBox(width: 10),
            Expanded(
              child: Tooltip(
                message: widget.message,
                child: Text(
                  widget.message,
                  key: widget.messageKey,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
            if (widget.detail != null && widget.detail!.isNotEmpty)
              TextButton(
                onPressed: () => _showDetail(context, l10n),
                child: Text(l10n.noticeDetails),
              ),
            if (widget.onDismiss != null)
              IconButton(
                tooltip: l10n.noticeDismiss,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                onPressed: widget.onDismiss,
                icon: const Icon(Icons.close, size: 18),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDetail(BuildContext context, AppLocalizations l10n) async {
    final detail = widget.detail!;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.noticeDetails),
        content: SizedBox(
          width: 480,
          child: SelectableText(detail),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: detail));
            },
            child: Text(l10n.noticeCopy),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  _NoticeColors _colors(ColorScheme scheme) {
    return switch (widget.kind) {
      NoticeKind.error => _NoticeColors(
          background: scheme.errorContainer.withValues(alpha: 0.55),
          foreground: scheme.onErrorContainer,
          icon: scheme.error,
        ),
      NoticeKind.success => _NoticeColors(
          background: scheme.primaryContainer.withValues(alpha: 0.65),
          foreground: scheme.onPrimaryContainer,
          icon: scheme.primary,
        ),
      NoticeKind.warning => _NoticeColors(
          background: scheme.tertiaryContainer.withValues(alpha: 0.7),
          foreground: scheme.onTertiaryContainer,
          icon: scheme.tertiary,
        ),
      NoticeKind.info => _NoticeColors(
          background: scheme.surfaceContainerLow,
          foreground: scheme.onSurface,
          icon: scheme.primary,
        ),
    };
  }
}

class _NoticeColors {
  const _NoticeColors({
    required this.background,
    required this.foreground,
    required this.icon,
  });

  final Color background;
  final Color foreground;
  final Color icon;
}
