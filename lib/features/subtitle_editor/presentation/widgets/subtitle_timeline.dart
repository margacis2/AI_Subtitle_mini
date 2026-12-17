import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/utilities/timestamp_utils.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../domain/entities/subtitle_cue.dart';

/// Interactive, zoomable, horizontally scrollable subtitle timeline synced with
/// [playheadMs] and supporting real-time cue boundary dragging.
class SubtitleTimeline extends StatefulWidget {
  final List<SubtitleCue> cues;
  final ValueListenable<int> playheadMs;
  final int totalDurationMs;
  final bool preventOverlap;
  final ValueChanged<int> onSeekMs;
  final void Function(int cueIndex, int newStartMs, int newEndMs) onCueTimingPreview;
  final void Function(int cueIndex, int finalStartMs, int finalEndMs) onCueTimingCommit;
  final void Function(int cueIndex) onSelectCue;

  const SubtitleTimeline({
    super.key,
    required this.cues,
    required this.playheadMs,
    required this.totalDurationMs,
    required this.preventOverlap,
    required this.onSeekMs,
    required this.onCueTimingPreview,
    required this.onCueTimingCommit,
    required this.onSelectCue,
  });

  @override
  State<SubtitleTimeline> createState() => _SubtitleTimelineState();
}

class _SubtitleTimelineState extends State<SubtitleTimeline> {
  final ScrollController _scrollCtrl = ScrollController();
  double _pxPerSecond = 52.0;
  int? _draggingCueIndex;
  int? _dragStartMs;
  int? _dragEndMs;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  int get _effectiveDurationMs {
    int maxEnd = widget.totalDurationMs;
    for (final c in widget.cues) {
      if (c.endMs > maxEnd) maxEnd = c.endMs;
    }
    return max(maxEnd + 4000, 15000);
  }

  int _dxToMs(double dx) {
    return ((dx / _pxPerSecond) * 1000.0).round();
  }

  void _beginEdgeDrag(int index) {
    AppHaptics.selection();
    setState(() {
      _draggingCueIndex = index;
      _dragStartMs = widget.cues[index].startMs;
      _dragEndMs = widget.cues[index].endMs;
    });
  }

  void _updateLeftEdge(int index, double deltaDx) {
    if (_draggingCueIndex != index || _dragStartMs == null || _dragEndMs == null) {
      return;
    }
    final deltaMs = _dxToMs(deltaDx);
    int minStart = 0;
    if (widget.preventOverlap && index > 0) {
      minStart = widget.cues[index - 1].endMs + 20;
    }
    final int maxStart = _dragEndMs! - 250;
    final int upperStart = maxStart < minStart ? minStart : maxStart;
    final int nextStart = (_dragStartMs! + deltaMs).clamp(minStart, upperStart);
    setState(() => _dragStartMs = nextStart);
    widget.onCueTimingPreview(index, nextStart, _dragEndMs!);
  }

  void _updateRightEdge(int index, double deltaDx) {
    if (_draggingCueIndex != index || _dragStartMs == null || _dragEndMs == null) {
      return;
    }
    final deltaMs = _dxToMs(deltaDx);
    final minEnd = _dragStartMs! + 250;
    int maxEnd = _effectiveDurationMs;
    if (widget.preventOverlap && index + 1 < widget.cues.length) {
      maxEnd = max(minEnd, widget.cues[index + 1].startMs - 20);
    }
    final nextEnd = (_dragEndMs! + deltaMs).clamp(minEnd, maxEnd);
    setState(() => _dragEndMs = nextEnd);
    widget.onCueTimingPreview(index, _dragStartMs!, nextEnd);
  }

  void _commitEdgeDrag(int index) {
    if (_draggingCueIndex != index || _dragStartMs == null || _dragEndMs == null) {
      return;
    }
    final s = _dragStartMs!;
    final e = _dragEndMs!;
    setState(() {
      _draggingCueIndex = null;
      _dragStartMs = null;
      _dragEndMs = null;
    });
    widget.onCueTimingCommit(index, s, e);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalMs = _effectiveDurationMs;
    final trackWidth = max(320.0, (totalMs / 1000.0) * _pxPerSecond);
    final tickIntervalSec = _pxPerSecond >= 75 ? 2 : (_pxPerSecond >= 40 ? 5 : 10);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border(
          bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.7)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Zoom & Header strip
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Row(
              children: [
                Icon(Icons.linear_scale_rounded, size: 14, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Timeline (drag edges)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 24),
                  style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  iconSize: 16,
                  tooltip: 'Zoom Out',
                  icon: const Icon(Icons.zoom_out_rounded),
                  onPressed: () {
                    AppHaptics.selection();
                    setState(() => _pxPerSecond = (_pxPerSecond - 12).clamp(24.0, 120.0));
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    '${_pxPerSecond.round()}px/s',
                    style: theme.textTheme.labelSmall?.copyWith(fontFamily: 'monospace'),
                  ),
                ),
                IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 24),
                  style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  iconSize: 16,
                  tooltip: 'Zoom In',
                  icon: const Icon(Icons.zoom_in_rounded),
                  onPressed: () {
                    AppHaptics.selection();
                    setState(() => _pxPerSecond = (_pxPerSecond + 12).clamp(24.0, 120.0));
                  },
                ),
              ],
            ),
          ),

          // Scrollable Time Ruler & Blocks
          SizedBox(
            height: 76,
            child: Scrollbar(
              controller: _scrollCtrl,
              interactive: true,
              child: SingleChildScrollView(
                controller: _scrollCtrl,
                scrollDirection: Axis.horizontal,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) {
                    final ms = _dxToMs(details.localPosition.dx).clamp(0, totalMs);
                    AppHaptics.selection();
                    widget.onSeekMs(ms);
                  },
                  child: SizedBox(
                    width: trackWidth,
                    height: 76,
                    child: Stack(
                      children: [
                        // Ruler ticks
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 20,
                          child: CustomPaint(
                            painter: _TimelineRulerPainter(
                              totalDurationMs: totalMs,
                              pxPerSecond: _pxPerSecond,
                              tickIntervalSec: tickIntervalSec,
                              tickColor: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
                            ),
                          ),
                        ),

                        // Cue blocks
                        for (int i = 0; i < widget.cues.length; i++)
                          _buildCueBlock(theme, i),

                        // Live Playhead Line
                        ValueListenableBuilder<int>(
                          valueListenable: widget.playheadMs,
                          builder: (_, posMs, __) {
                            final x = ((posMs.clamp(0, totalMs)) / 1000.0) * _pxPerSecond;
                            return Positioned(
                              left: x,
                              top: 0,
                              bottom: 0,
                              child: IgnorePointer(
                                child: Container(
                                  width: 2,
                                  color: Colors.redAccent,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCueBlock(ThemeData theme, int index) {
    final cue = widget.cues[index];
    final startMs = _draggingCueIndex == index && _dragStartMs != null ? _dragStartMs! : cue.startMs;
    final endMs = _draggingCueIndex == index && _dragEndMs != null ? _dragEndMs! : cue.endMs;
    final left = (startMs / 1000.0) * _pxPerSecond;
    final rawWidth = ((endMs - startMs) / 1000.0) * _pxPerSecond;
    final blockWidth = max(24.0, rawWidth);
    final hasOverlap = index + 1 < widget.cues.length && endMs > widget.cues[index + 1].startMs;
    final isDragging = _draggingCueIndex == index;

    return Positioned(
      left: left,
      top: 22,
      width: blockWidth,
      height: 44,
      child: GestureDetector(
        onTap: () {
          AppHaptics.selection();
          widget.onSeekMs(startMs);
          widget.onSelectCue(index);
        },
        child: Container(
          decoration: BoxDecoration(
            color: hasOverlap
                ? Colors.redAccent.withValues(alpha: 0.25)
                : (isDragging
                    ? theme.colorScheme.primary.withValues(alpha: 0.35)
                    : theme.colorScheme.primaryContainer.withValues(alpha: 0.78)),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: hasOverlap
                  ? Colors.redAccent
                  : (isDragging ? theme.colorScheme.primary : theme.colorScheme.primary.withValues(alpha: 0.55)),
              width: isDragging ? 1.8 : 1.0,
            ),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '#${cue.cueIndex} ${cue.text}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    Text(
                      TimestampUtils.formatDuration(startMs),
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 8.5,
                        fontFamily: 'monospace',
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              // Left resize handle
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 12,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (_) => _beginEdgeDrag(index),
                  onHorizontalDragUpdate: (d) => _updateLeftEdge(index, d.delta.dx),
                  onHorizontalDragEnd: (_) => _commitEdgeDrag(index),
                  child: Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.3),
                      borderRadius: const BorderRadius.horizontal(left: Radius.circular(5)),
                    ),
                  ),
                ),
              ),
              // Right resize handle
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: 12,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (_) => _beginEdgeDrag(index),
                  onHorizontalDragUpdate: (d) => _updateRightEdge(index, d.delta.dx),
                  onHorizontalDragEnd: (_) => _commitEdgeDrag(index),
                  child: Container(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.3),
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(5)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineRulerPainter extends CustomPainter {
  final int totalDurationMs;
  final double pxPerSecond;
  final int tickIntervalSec;
  final Color tickColor;

  _TimelineRulerPainter({
    required this.totalDurationMs,
    required this.pxPerSecond,
    required this.tickIntervalSec,
    required this.tickColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tickColor
      ..strokeWidth = 1;
    final maxSec = (totalDurationMs / 1000).ceil();

    for (int s = 0; s <= maxSec; s += tickIntervalSec) {
      final x = s * pxPerSecond;
      canvas.drawLine(Offset(x, 10), Offset(x, 20), paint);
      final tp = TextPainter(
        text: TextSpan(
          text: TimestampUtils.formatDuration(s * 1000),
          style: TextStyle(fontSize: 9, color: tickColor, fontFamily: 'monospace'),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x + 3, 1));
    }
  }

  @override
  bool shouldRepaint(covariant _TimelineRulerPainter oldDelegate) {
    return oldDelegate.totalDurationMs != totalDurationMs ||
        oldDelegate.pxPerSecond != pxPerSecond ||
        oldDelegate.tickIntervalSec != tickIntervalSec;
  }
}
