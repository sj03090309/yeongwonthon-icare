import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'request_failure.dart';

class RecoveryNotice extends StatefulWidget {
  const RecoveryNotice({
    super.key,
    required this.kind,
    required this.title,
    required this.message,
    this.onRetry,
    this.retryLabel = '다시 불러오기',
    this.retryingLabel = '다시 불러오는 중…',
  });

  factory RecoveryNotice.forFailure(
    IcareRequestFailure failure, {
    Key? key,
    required String title,
    String? previousContent,
    Future<void> Function()? onRetry,
    String retryLabel = '다시 불러오기',
    String retryingLabel = '다시 불러오는 중…',
  }) {
    return RecoveryNotice(
      key: key,
      kind: failure.kind,
      title: failure.title ?? title,
      message: previousContent == null
          ? failure.message
          : '${failure.message}\n$previousContent',
      onRetry: onRetry,
      retryLabel: retryLabel,
      retryingLabel: retryingLabel,
    );
  }

  final RecoveryKind kind;
  final String title, message;
  final Future<void> Function()? onRetry;
  final String retryLabel, retryingLabel;

  @override
  State<RecoveryNotice> createState() => _RecoveryNoticeState();
}

class _RecoveryNoticeState extends State<RecoveryNotice> {
  bool _retrying = false;

  Future<void> _retry() async {
    final retry = widget.onRetry;
    if (_retrying || retry == null) return;
    setState(() => _retrying = true);
    try {
      await retry();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Palette.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Palette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ExcludeSemantics(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: .88, end: 1),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: _RecoveryGlyph(kind: widget.kind),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              container: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: lettering(20, weight: FontWeight.w800, height: 1.3),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    widget.message,
                    style: lettering(14, color: Palette.muted),
                  ),
                ],
              ),
            ),
            if (widget.onRetry != null) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: _retrying,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    textStyle: lettering(
                      15,
                      weight: FontWeight.w700,
                    ).copyWith(fontFamily: parentFontFamily),
                    backgroundColor: Palette.forest,
                    foregroundColor: Palette.white,
                    disabledBackgroundColor: Palette.mint,
                    disabledForegroundColor: Palette.forest,
                  ),
                  onPressed: _retrying ? null : _retry,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ExcludeSemantics(
                        child: SizedBox.square(
                          dimension: 20,
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            child: _retrying && !reduceMotion
                                ? const Center(
                                    child: SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Palette.forest,
                                      ),
                                    ),
                                  )
                                : const Icon(Icons.refresh_rounded, size: 20),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          _retrying ? widget.retryingLabel : widget.retryLabel,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecoveryGlyph extends StatelessWidget {
  const _RecoveryGlyph({required this.kind});

  final RecoveryKind kind;

  @override
  Widget build(BuildContext context) {
    final (icon, background, foreground) = switch (kind) {
      RecoveryKind.connection => (
        Icons.wifi_off_rounded,
        Palette.mint,
        Palette.forest,
      ),
      RecoveryKind.timeout => (
        Icons.hourglass_bottom_rounded,
        const Color(0xFFF6EAD4),
        const Color(0xFF704816),
      ),
      RecoveryKind.unexpected => (
        Icons.error_outline_rounded,
        const Color(0xFFF6EAD4),
        const Color(0xFF704816),
      ),
      RecoveryKind.informational => (
        Icons.info_outline_rounded,
        Palette.mint,
        Palette.forest,
      ),
    };
    return SizedBox(
      width: 60,
      height: 53,
      child: Stack(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(17),
            ),
            child: SizedBox(
              width: 54,
              height: 50,
              child: Icon(icon, size: 25, color: foreground),
            ),
          ),
          PositionedDirectional(
            end: 0,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: foreground,
                shape: BoxShape.circle,
                border: Border.all(color: Palette.white, width: 2),
              ),
              child: const SizedBox.square(dimension: 12),
            ),
          ),
        ],
      ),
    );
  }
}
