import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Renders a WhatsApp-style video preview card in chat bubbles:
/// uses [thumbUrl] when available, otherwise loads the first frame from [videoUrl].
class VideoThumbnailPreview extends StatefulWidget {
  final String videoUrl;
  final String? thumbUrl;
  final double? initialDurationSeconds;
  final VoidCallback onTap;

  const VideoThumbnailPreview({
    super.key,
    required this.videoUrl,
    this.thumbUrl,
    this.initialDurationSeconds,
    required this.onTap,
  });

  @override
  State<VideoThumbnailPreview> createState() => _VideoThumbnailPreviewState();
}

class _VideoThumbnailPreviewState extends State<VideoThumbnailPreview> {
  static const int _maxConcurrentControllers = 2;
  static int _activeControllers = 0;
  static final List<VoidCallback> _pendingQueue = [];

  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _hasError = false;
  bool _holdsSlot = false;
  VoidCallback? _queuedCallback;
  Duration? _duration;

  bool get _hasThumb => widget.thumbUrl != null && widget.thumbUrl!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    if (widget.initialDurationSeconds != null && widget.initialDurationSeconds! > 0) {
      _duration = Duration(seconds: widget.initialDurationSeconds!.toInt());
    }
    if (!_hasThumb) {
      _scheduleInitFirstFrame();
    }
  }

  void _scheduleInitFirstFrame() {
    if (_activeControllers < _maxConcurrentControllers) {
      _acquireSlotAndInit();
    } else {
      void cb() {
        _queuedCallback = null;
        if (mounted && !_hasError && _controller == null) {
          _acquireSlotAndInit();
        }
      }

      _queuedCallback = cb;
      _pendingQueue.add(cb);
    }
  }

  void _acquireSlotAndInit() {
    _activeControllers++;
    _holdsSlot = true;
    _initFirstFrame();
  }

  void _releaseSlot() {
    if (!_holdsSlot) return;
    _holdsSlot = false;
    if (_activeControllers > 0) _activeControllers--;
    while (_pendingQueue.isNotEmpty &&
        _activeControllers < _maxConcurrentControllers) {
      final next = _pendingQueue.removeAt(0);
      next();
    }
  }

  Future<void> _initFirstFrame() async {
    final uri = Uri.tryParse(widget.videoUrl);
    if (uri == null || !uri.hasScheme) {
      _releaseSlot();
      if (mounted) setState(() => _hasError = true);
      return;
    }

    final controller = VideoPlayerController.networkUrl(uri);
    _controller = controller;
    try {
      await controller.initialize().timeout(const Duration(seconds: 10));
      await controller.setVolume(0);
      if (!mounted) {
        await controller.dispose();
        _controller = null;
        _releaseSlot();
        return;
      }
      setState(() {
        _initialized = true;
        if (_duration == null && controller.value.duration > Duration.zero) {
          _duration = controller.value.duration;
        }
      });
    } catch (_) {
      await controller.dispose();
      _controller = null;
      _releaseSlot();
      if (mounted) {
        setState(() => _hasError = true);
      }
    }
  }

  @override
  void dispose() {
    if (_queuedCallback != null) {
      _pendingQueue.remove(_queuedCallback);
      _queuedCallback = null;
    }
    _controller?.dispose();
    _controller = null;
    _releaseSlot();
    super.dispose();
  }

  String _formatDuration(Duration? d) {
    if (d == null || d <= Duration.zero) return '';
    final min = d.inMinutes;
    final sec = d.inSeconds % 60;
    return '$min:${sec.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final durationStr = _formatDuration(_duration);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: 245,
          minHeight: 170,
          maxHeight: 170,
        ),
        child: Container(
          color: const Color(0xFF14181F),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_hasThumb)
                CachedNetworkImage(
                  imageUrl: widget.thumbUrl!,
                  fit: BoxFit.cover,
                  placeholder: (_, __) => Container(color: const Color(0xFF14181F)),
                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                )
              else if (_initialized && _controller != null && _controller!.value.isInitialized)
                ClipRect(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: _controller!.value.size.width > 0
                          ? _controller!.value.size.width
                          : 245,
                      height: _controller!.value.size.height > 0
                          ? _controller!.value.size.height
                          : 170,
                      child: VideoPlayer(_controller!),
                    ),
                  ),
                )
              else if (!_hasError)
                const Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white38,
                    ),
                  ),
                ),

              // Subtle bottom gradient for duration legibility
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.48),
                      ],
                      stops: const [0.55, 1.0],
                    ),
                  ),
                ),
              ),

              // Centered play button
              Center(
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.8),
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),

              // WhatsApp-style compact duration pill in bottom-left
              if (durationStr.isNotEmpty)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.videocam_rounded, color: Colors.white, size: 12),
                        const SizedBox(width: 4),
                        Text(
                          durationStr,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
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
