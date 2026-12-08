import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

/// Notion Calendar-inspired "Jump to Today" button with stacked edge cards
/// indicating direction and distance when browsing away from today.
/// Optionally supports horizontal drag-to-scrub (pull left to look back).
class NotionTodayTrailButton extends StatefulWidget {
  const NotionTodayTrailButton({
    super.key,
    required this.todayDay,
    required this.dayOffset,
    required this.onTap,
    this.onScrubDays,
  });

  final int todayDay;

  /// `selectedDate.difference(today).inDays`.
  /// Positive = browsing future (trail extends left); negative = past (right).
  final int dayOffset;
  final VoidCallback onTap;

  /// Called with delta days (`-1` when pulled left, `+1` when pushed right).
  final ValueChanged<int>? onScrubDays;

  @override
  State<NotionTodayTrailButton> createState() => _NotionTodayTrailButtonState();
}

class _NotionTodayTrailButtonState extends State<NotionTodayTrailButton> {
  double _dragAccum = 0;
  double _visualPull = 0;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dist = widget.dayOffset.abs().clamp(0, 3);
    final dir = widget.dayOffset > 0 ? -1.0 : 1.0;
    final away = widget.dayOffset != 0;
    final trailColor = colors.onSurface.withValues(alpha: 0.14);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onTap();
      },
      onHorizontalDragStart: widget.onScrubDays == null
          ? null
          : (_) {
              _dragAccum = 0;
              HapticFeedback.selectionClick();
            },
      onHorizontalDragUpdate: widget.onScrubDays == null
          ? null
          : (details) {
              _dragAccum += details.delta.dx;
              setState(() {
                _visualPull = (_visualPull + details.delta.dx * 0.45).clamp(-12.0, 10.0);
              });
              const stepPx = 26.0;
              if (_dragAccum <= -stepPx) {
                _dragAccum += stepPx;
                widget.onScrubDays!(-1);
              } else if (_dragAccum >= stepPx) {
                _dragAccum -= stepPx;
                widget.onScrubDays!(1);
              }
            },
      onHorizontalDragEnd: widget.onScrubDays == null
          ? null
          : (_) => setState(() {
              _dragAccum = 0;
              _visualPull = 0;
            }),
      onHorizontalDragCancel: widget.onScrubDays == null
          ? null
          : () => setState(() {
              _dragAccum = 0;
              _visualPull = 0;
            }),
      child: SizedBox(
        width: 56,
        height: 36,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            for (var i = 3; i >= 1; i--)
              AnimatedOpacity(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                opacity: i <= dist ? (0.9 - i * 0.22) : 0.0,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  width: 28,
                  height: 28 - (i * 2.0),
                  transform: Matrix4.translationValues(
                    i <= dist ? dir * i * 4.0 : 0.0,
                    0,
                    0,
                  ),
                  decoration: BoxDecoration(
                    color: trailColor,
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
            AnimatedContainer(
              duration: _visualPull != 0
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: 32,
              height: 32,
              transform: Matrix4.translationValues(_visualPull, 0, 0),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: away ? colors.surfaceContainerLow : colors.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: away ? colors.primary : colors.outlineVariant,
                ),
              ),
              child: Text(
                '${widget.todayDay}',
                style: monoFigureStyle(
                  context,
                  fontSize: 12,
                  color: away ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Joi-inspired pull-down shell that reveals a recessed daily summary above
/// the foreground content via drag or handle tap.
class JoiPullSummaryShell extends StatefulWidget {
  const JoiPullSummaryShell({
    super.key,
    required this.summary,
    required this.child,
    this.header,
    this.revealHeight = 148,
    this.pullHint = 'Pull for summary',
    this.handleKey,
  });

  final Widget summary;
  final Widget child;
  final Widget? header;
  final double revealHeight;
  final String pullHint;
  final Key? handleKey;

  @override
  State<JoiPullSummaryShell> createState() => _JoiPullSummaryShellState();
}

class _JoiPullSummaryShellState extends State<JoiPullSummaryShell> {
  double _offset = 0;
  bool _dragging = false;
  bool _wasOpenAtDragStart = false;

  bool get _isOpen => _offset >= widget.revealHeight * 0.5;

  bool _shouldOpenAfterDrag({double velocity = 0}) {
    if (velocity > 180) return true;
    if (velocity < -120) return false;
    return _wasOpenAtDragStart
        ? _offset > widget.revealHeight - 18
        : _offset > widget.revealHeight * 0.25;
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() {
      _dragging = false;
      _offset = _isOpen ? 0 : widget.revealHeight;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final progress = (_offset / widget.revealHeight).clamp(0.0, 1.0);

    return ColoredBox(
      color: colors.surfaceContainerLowest,
      child: Stack(
        children: [
          // Recessed summary behind the foreground sheet
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: widget.revealHeight,
            child: Opacity(
              opacity: (0.25 + 0.75 * progress).clamp(0.0, 1.0),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: widget.summary,
              ),
            ),
          ),
          // Foreground sheet that slides down on drag or handle tap
          AnimatedPositioned(
            duration: _dragging
                ? Duration.zero
                : const Duration(milliseconds: 380),
            curve: Curves.easeOutBack,
            top: _offset,
            left: 0,
            right: 0,
            bottom: -_offset,
            child: Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(progress > 0.02 ? 20 : 0),
                ),
                side: progress > 0.02
                    ? BorderSide(color: colors.outlineVariant)
                    : BorderSide.none,
              ),
              child: Column(
                children: [
                  GestureDetector(
                    key: widget.handleKey,
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggle,
                    onVerticalDragStart: (_) => setState(() {
                      _dragging = true;
                      _wasOpenAtDragStart = _isOpen;
                    }),
                    onVerticalDragUpdate: (details) {
                      setState(() {
                        _offset = (_offset + details.delta.dy).clamp(
                          0.0,
                          widget.revealHeight + 28,
                        );
                      });
                    },
                    onVerticalDragEnd: (details) {
                      final shouldOpen = _shouldOpenAfterDrag(
                        velocity: details.primaryVelocity ?? 0,
                      );
                      HapticFeedback.selectionClick();
                      setState(() {
                        _dragging = false;
                        _offset = shouldOpen ? widget.revealHeight : 0;
                      });
                    },
                    onVerticalDragCancel: () {
                      setState(() {
                        _dragging = false;
                        _offset = _isOpen ? widget.revealHeight : 0;
                      });
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          height: 28,
                          child: Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: colors.onSurfaceVariant.withValues(
                                  alpha: 0.35,
                                ),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                        if (widget.header != null) widget.header!,
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            if (notification is OverscrollNotification &&
                                notification.overscroll < 0) {
                              if (!_dragging) _wasOpenAtDragStart = _isOpen;
                              setState(() {
                                _dragging = true;
                                _offset =
                                    (_offset - notification.overscroll * 0.75)
                                        .clamp(0.0, widget.revealHeight + 28);
                              });
                            } else if (notification is ScrollEndNotification &&
                                _dragging) {
                              final shouldOpen = _shouldOpenAfterDrag();
                              HapticFeedback.selectionClick();
                              setState(() {
                                _dragging = false;
                                _offset = shouldOpen ? widget.revealHeight : 0;
                              });
                            }
                            return false;
                          },
                          child: widget.child,
                        ),
                        // Block inner scrolling while summary is open so nudging up closes cleanly
                        if (_isOpen)
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _toggle,
                              onVerticalDragStart: (_) => setState(() {
                                _dragging = true;
                                _wasOpenAtDragStart = true;
                              }),
                              onVerticalDragUpdate: (details) {
                                setState(() {
                                  _offset = (_offset + details.delta.dy).clamp(
                                    0.0,
                                    widget.revealHeight + 28,
                                  );
                                });
                              },
                              onVerticalDragEnd: (details) {
                                final shouldOpen = _shouldOpenAfterDrag(
                                  velocity: details.primaryVelocity ?? 0,
                                );
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _dragging = false;
                                  _offset = shouldOpen ? widget.revealHeight : 0;
                                });
                              },
                              onVerticalDragCancel: () => setState(() {
                                _dragging = false;
                                _offset = widget.revealHeight;
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
