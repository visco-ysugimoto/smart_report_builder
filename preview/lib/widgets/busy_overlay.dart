import 'dart:async';

import 'package:flutter/material.dart';
import 'package:smart_report_preview/l10n/app_localizations.dart';

/// 重い処理中に画面全体へ半透明の進行表示を重ねる。
class BusyOverlay extends StatefulWidget {
  const BusyOverlay({
    super.key,
    required this.busy,
    required this.message,
    required this.child,
  });

  final bool busy;
  final String? message;
  final Widget child;

  @override
  State<BusyOverlay> createState() => _BusyOverlayState();
}

class _BusyOverlayState extends State<BusyOverlay> {
  Timer? _timer;
  Timer? _showTimer;
  bool _visible = false;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    if (widget.busy) _startTimer();
  }

  @override
  void didUpdateWidget(covariant BusyOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.busy && !oldWidget.busy) {
      _startTimer();
    } else if (!widget.busy && oldWidget.busy) {
      _stopTimer();
    }
  }

  void _startTimer() {
    _elapsedSeconds = 0;
    _timer?.cancel();
    _showTimer?.cancel();
    _visible = false;
    // 短い処理で画面が点滅しないよう、表示だけ少し遅らせる。入力は直ちに止める。
    _showTimer = Timer(const Duration(milliseconds: 180), () {
      if (mounted && widget.busy) setState(() => _visible = true);
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _stopTimer();
    super.dispose();
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    _showTimer?.cancel();
    _showTimer = null;
    _visible = false;
    _elapsedSeconds = 0;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final message = widget.message;
  return Stack(
      children: [
        widget.child,
        if (widget.busy && !_visible)
          const Positioned.fill(
            child: AbsorbPointer(
              child: SizedBox.expand(),
            ),
          ),
        if (widget.busy && _visible)
          Positioned.fill(
            child: AbsorbPointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.28),
                child: Center(
                  child: Semantics(
                    liveRegion: true,
                    label: message ?? l10n.workingPleaseWait,
                    child: Material(
                      elevation: 8,
                      borderRadius: BorderRadius.circular(12),
                      color: Theme.of(context).colorScheme.surface,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 22,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 28,
                                height: 28,
                                child: CircularProgressIndicator(strokeWidth: 3),
                              ),
                              if (message != null && message.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                Text(
                                  message,
                                  textAlign: TextAlign.center,
                                  style:
                                      Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                              const SizedBox(height: 8),
                              Text(
                                l10n.busyElapsed(_elapsedSeconds),
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(fontSize: 12),
                              ),
                              if (_elapsedSeconds >= 30) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _elapsedSeconds >= 150
                                      ? l10n.busyNearTimeout
                                      : l10n.busySlowHint,
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontSize: 12,
                                        height: 1.35,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}