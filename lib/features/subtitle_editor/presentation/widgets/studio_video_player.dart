import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../app/theme/app_tokens.dart';
import '../../../../core/utils/app_haptics.dart';
import '../../../../core/utilities/timestamp_utils.dart';
import '../../../../domain/entities/subtitle_cue.dart';
import '../../../../domain/entities/subtitle_style.dart';

/// Studio-grade Media3/ExoPlayer wrapper with:
/// - Real buffering & error states (no fake preview)
/// - Isolated playhead ValueListenableBuilder (no parent editor rebuilds)
/// - Subtitle overlay + CC visibility toggle
/// - -5s / +5s seek, speed 0.5x-2.0x, mute/volume, fullscreen toggle
class StudioVideoPlayer extends StatefulWidget {
  final VideoPlayerController? controller;
  final bool hasMedia;
  final bool isInitializing;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final ValueListenable<int> playheadMs;
  final SubtitleCue? Function(int posMs) activeCueAt;
  final SubtitleStyle style;
  final int subtitleOffsetMs;
  final bool dualLanguagePreview;
  final bool isFullscreen;
  final bool isLandscape;
  final VoidCallback onToggleFullscreen;

  const StudioVideoPlayer({
    super.key,
    required this.controller,
    required this.hasMedia,
    required this.isInitializing,
    this.errorMessage,
    this.onRetry,
    required this.playheadMs,
    required this.activeCueAt,
    required this.style,
    this.subtitleOffsetMs = 0,
    this.dualLanguagePreview = false,
    required this.isFullscreen,
    required this.isLandscape,
    required this.onToggleFullscreen,
  });

  @override
  State<StudioVideoPlayer> createState() => _StudioVideoPlayerState();
}

class _StudioVideoPlayerState extends State<StudioVideoPlayer> {
  bool _showControls = true;
  bool _showSubtitles = true;
  bool _isMuted = false;
  double _playbackSpeed = 1.0;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _scheduleHideControls();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    final ctrl = widget.controller;
    if (ctrl != null && ctrl.value.isInitialized && ctrl.value.isPlaying) {
      _hideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showControls = false);
      });
    }
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHideControls();
  }

  Future<void> _seekBy(int deltaMs) async {
    final ctrl = widget.controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    AppHaptics.selection();
    final total = ctrl.value.duration.inMilliseconds;
    final target = (ctrl.value.position.inMilliseconds + deltaMs).clamp(0, total);
    await ctrl.seekTo(Duration(milliseconds: target));
    _scheduleHideControls();
  }

  Future<void> _togglePlayPause() async {
    final ctrl = widget.controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    AppHaptics.light();
    if (ctrl.value.isPlaying) {
      await ctrl.pause();
    } else {
      await ctrl.play();
    }
    if (mounted) setState(() {});
    _scheduleHideControls();
  }

  Future<void> _toggleMute() async {
    final ctrl = widget.controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    AppHaptics.selection();
    _isMuted = !_isMuted;
    await ctrl.setVolume(_isMuted ? 0.0 : 1.0);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;

    if (widget.errorMessage != null) {
      return Container(
        color: Colors.black,
        padding: const EdgeInsets.all(AppTokens.space20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline_rounded, color: AppTokens.danger, size: 36),
            const SizedBox(height: AppTokens.space8),
            Text(
              widget.errorMessage!,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.onRetry != null) ...[
              const SizedBox(height: AppTokens.space12),
              OutlinedButton.icon(
                onPressed: widget.onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry Player'),
              ),
            ],
          ],
        ),
      );
    }

    if (ctrl == null || !ctrl.value.isInitialized) {
      return Container(
        color: Colors.black,
        padding: const EdgeInsets.all(AppTokens.space20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.isInitializing) ...[
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(height: AppTokens.space12),
              const Text(
                'Loading media stream...',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ] else ...[
              const Icon(Icons.movie_outlined, size: 44, color: Colors.white38),
              const SizedBox(height: AppTokens.space8),
              Text(
                widget.hasMedia
                    ? 'Media unavailable or permission revoked'
                    : 'No media attached to project',
                style: const TextStyle(color: Colors.white60, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      );
    }

    final rawAr = ctrl.value.aspectRatio;
    final aspectRatio = (rawAr.isFinite && rawAr > 0.1) ? rawAr : (16 / 9);

    return GestureDetector(
      onTap: _toggleControls,
      child: Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: AspectRatio(
          aspectRatio: aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              VideoPlayer(ctrl),

              // Live Subtitle Overlay
              if (_showSubtitles)
                LayoutBuilder(
                  builder: (context, constraints) {
                    final boxW = constraints.maxWidth;
                    final boxH = constraints.maxHeight;
                    final isPortraitVideo = aspectRatio < 1.0;
                    final widthScale = (boxW / 380.0).clamp(
                      0.45,
                      widget.isFullscreen ? 0.95 : 0.78,
                    );
                    final effectiveFontSize = (widget.style.fontSize *
                            (widget.isLandscape ? 1.05 : widthScale))
                        .clamp(9.5, isPortraitVideo ? 15.0 : 22.0);
                    final hMargin = (boxW * 0.04).clamp(6.0, 18.0);
                    final vMargin = widget.isFullscreen
                        ? (boxH * 0.08).clamp(14.0, 36.0)
                        : (boxH * 0.06).clamp(8.0, 20.0);
                    final bottomClearance =
                        (_showControls &&
                                widget.style.alignment !=
                                    SubtitleAlignment.topCenter)
                            ? (vMargin + 38.0)
                            : vMargin;

                    return ValueListenableBuilder<int>(
                      valueListenable: widget.playheadMs,
                      builder: (context, posMs, _) {
                        final effectiveMs =
                            (posMs - widget.subtitleOffsetMs).clamp(0, 86400000);
                        final activeCue = widget.activeCueAt(effectiveMs);
                        if (activeCue == null || activeCue.text.trim().isEmpty) {
                          return const SizedBox.shrink();
                        }
                        final hasDualOriginal = widget.dualLanguagePreview &&
                            activeCue.originalText != null &&
                            activeCue.originalText!.trim().isNotEmpty &&
                            activeCue.originalText!.trim() !=
                                activeCue.text.trim();

                        return Align(
                          alignment: widget.style.alignment.alignment,
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: hMargin,
                              right: hMargin,
                              top: vMargin,
                              bottom: bottomClearance,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: boxW * 0.92,
                                maxHeight: boxH * 0.42,
                              ),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: isPortraitVideo ? 8 : 10,
                                  vertical: isPortraitVideo ? 3 : 4,
                                ),
                              decoration: BoxDecoration(
                                color: widget.style.backgroundColor,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (hasDualOriginal) ...[
                                    Text(
                                      activeCue.originalText!,
                                      textAlign:
                                          widget.style.alignment.textAlign,
                                      maxLines: isPortraitVideo ? 2 : 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: widget.style.fontFamily,
                                        fontSize: (effectiveFontSize * 0.78)
                                            .clamp(8.5, 16.0),
                                        height: 1.2,
                                        fontStyle: FontStyle.italic,
                                        color: widget.style.textColor
                                            .withValues(alpha: 0.84),
                                        shadows: widget.style.outlineWidth > 0
                                            ? [
                                                Shadow(
                                                  color:
                                                      widget.style.outlineColor,
                                                  blurRadius:
                                                      widget.style.outlineWidth *
                                                          2,
                                                ),
                                              ]
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                  ],
                                  Text(
                                    activeCue.text,
                                    textAlign: widget.style.alignment.textAlign,
                                    maxLines: isPortraitVideo ? 3 : 4,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: widget.style.fontFamily,
                                      fontSize: effectiveFontSize,
                                      height: 1.25,
                                      fontWeight: widget.style.isBold
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                      fontStyle: widget.style.isItalic
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                      color: widget.style.textColor,
                                      shadows: widget.style.outlineWidth > 0
                                          ? [
                                              Shadow(
                                                color:
                                                    widget.style.outlineColor,
                                                blurRadius:
                                                    widget.style.outlineWidth *
                                                        2,
                                              ),
                                            ]
                                          : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                      },
                    );
                  },
                ),

              // Buffering Indicator
              ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: ctrl,
                builder: (_, val, _) {
                  if (!val.isBuffering) return const SizedBox.shrink();
                  return const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  );
                },
              ),

              // Center Transport Controls
              if (_showControls)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.replay_5_rounded, color: Colors.white),
                          tooltip: 'Back 5s',
                          onPressed: () => _seekBy(-5000),
                        ),
                        IconButton(
                          iconSize: 34,
                          icon: Icon(
                            ctrl.value.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                          ),
                          onPressed: _togglePlayPause,
                        ),
                        IconButton(
                          icon: const Icon(Icons.forward_5_rounded, color: Colors.white),
                          tooltip: 'Forward 5s',
                          onPressed: () => _seekBy(5000),
                        ),
                      ],
                    ),
                  ),
                ),

              // Bottom Scrubber & Controls
              if (_showControls)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.transparent, Colors.black87],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: ValueListenableBuilder<int>(
                      valueListenable: widget.playheadMs,
                      builder: (context, posMs, _) {
                        final totalMs = ctrl.value.duration.inMilliseconds.toDouble();
                        return Row(
                          children: [
                            Expanded(
                              child: SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 6,
                                  ),
                                  overlayShape: const RoundSliderOverlayShape(
                                    overlayRadius: 12,
                                  ),
                                ),
                                child: Slider(
                                  value: posMs
                                      .toDouble()
                                      .clamp(0.0, totalMs > 0 ? totalMs : 1.0),
                                  min: 0.0,
                                  max: totalMs > 0 ? totalMs : 1.0,
                                  onChanged: (val) {
                                    ctrl.seekTo(Duration(milliseconds: val.toInt()));
                                    _scheduleHideControls();
                                  },
                                ),
                              ),
                            ),
                            Text(
                              '${TimestampUtils.formatDuration(posMs)}/${TimestampUtils.formatDuration(totalMs.toInt())}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontFamily: 'monospace',
                              ),
                            ),
                            IconButton(
                              iconSize: 18,
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              icon: Icon(
                                _showSubtitles
                                    ? Icons.closed_caption_rounded
                                    : Icons.closed_caption_disabled_rounded,
                                color: _showSubtitles ? Colors.white : Colors.white54,
                              ),
                              tooltip: _showSubtitles ? 'Hide Subtitles' : 'Show Subtitles',
                              onPressed: () {
                                AppHaptics.selection();
                                setState(() => _showSubtitles = !_showSubtitles);
                              },
                            ),
                            IconButton(
                              iconSize: 18,
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              icon: Icon(
                                _isMuted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                color: Colors.white,
                              ),
                              tooltip: _isMuted ? 'Unmute' : 'Mute',
                              onPressed: _toggleMute,
                            ),
                            PopupMenuButton<double>(
                              tooltip: 'Playback Speed',
                              onSelected: (speed) {
                                AppHaptics.selection();
                                setState(() => _playbackSpeed = speed);
                                ctrl.setPlaybackSpeed(speed);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 0.5, child: Text('0.5x')),
                                PopupMenuItem(value: 0.75, child: Text('0.75x')),
                                PopupMenuItem(value: 1.0, child: Text('1.0x (Normal)')),
                                PopupMenuItem(value: 1.25, child: Text('1.25x')),
                                PopupMenuItem(value: 1.5, child: Text('1.5x')),
                                PopupMenuItem(value: 2.0, child: Text('2.0x')),
                              ],
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '${_playbackSpeed}x',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                            IconButton(
                              iconSize: 19,
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                              icon: Icon(
                                widget.isFullscreen
                                    ? Icons.fullscreen_exit_rounded
                                    : Icons.fullscreen_rounded,
                                color: Colors.white,
                              ),
                              tooltip: widget.isFullscreen
                                  ? 'Exit Fullscreen'
                                  : 'Fullscreen',
                              onPressed: widget.onToggleFullscreen,
                            ),
                          ],
                        );
                      },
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
