import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/services/audio_cache_service.dart';
import 'voice_waveform_widget.dart';

class AudioPlayerBubble extends StatefulWidget {
  final String audioUrl;
  final bool isOutgoing;
  final String? fileName;
  final double? initialDurationSeconds;
  final String? transcribedText;

  const AudioPlayerBubble({
    super.key,
    required this.audioUrl,
    required this.isOutgoing,
    this.fileName,
    this.initialDurationSeconds,
    this.transcribedText,
  });

  @override
  State<AudioPlayerBubble> createState() => _AudioPlayerBubbleState();
}

class _AudioPlayerBubbleState extends State<AudioPlayerBubble> {
  AudioPlayer? _player;
  PlayerState _playerState = PlayerState.stopped;
  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _isLoading = false;
  bool _isSeeking = false;
  double _playbackSpeed = 1.0;

  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<void>? _completeSub;

  String get _cleanAudioUrl {
    var u = widget.audioUrl.trim();
    if (u.isNotEmpty && u.startsWith('/')) {
      u = '${AppConfig.defaultBaseUrl}$u';
    }
    return u;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialDurationSeconds != null && widget.initialDurationSeconds! > 0) {
      _duration = Duration(milliseconds: (widget.initialDurationSeconds! * 1000).round());
    }
    _checkCachedDurationOnly();
  }

  Future<void> _checkCachedDurationOnly() async {
    final url = _cleanAudioUrl;
    if (url.isEmpty || _duration > Duration.zero) return;
    // Only check disk cache path without spawning a native AudioPlayer instance
    await AudioCacheService().getCachedFilePath(url);
  }

  AudioPlayer _ensurePlayer() {
    if (_player != null) return _player!;
    final player = AudioPlayer();
    _player = player;
    _initAudioListeners(player);
    return player;
  }

  Future<Source> _resolveSource() async {
    final url = _cleanAudioUrl;
    final cached = await AudioCacheService().getCachedFilePath(url);
    if (cached != null && File(cached).existsSync()) {
      return DeviceFileSource(cached);
    }
    if (url.startsWith('file://')) {
      return DeviceFileSource(url.replaceFirst('file://', ''));
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      if (File(url).existsSync()) {
        return DeviceFileSource(url);
      }
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      unawaited(AudioCacheService().cacheAudioFile(url));
    }
    return UrlSource(url);
  }

  void _initAudioListeners(AudioPlayer player) {
    _stateSub = player.onPlayerStateChanged.listen((state) {
      if (mounted) {
        setState(() {
          _playerState = state;
          if (state == PlayerState.playing || state == PlayerState.paused || state == PlayerState.completed) {
            _isLoading = false;
          }
        });
      }
    }, onError: (Object error, StackTrace stackTrace) {
      _handleAudioStreamError(player);
    });

    _durationSub = player.onDurationChanged.listen((dur) {
      if (mounted && dur > Duration.zero) {
        setState(() {
          _duration = dur;
          _isLoading = false;
        });
      }
    }, onError: (Object error, StackTrace stackTrace) {
      _handleAudioStreamError(player);
    });

    _positionSub = player.onPositionChanged.listen((pos) {
      if (mounted && !_isSeeking) {
        setState(() {
          _position = pos;
          if (pos > _duration) {
            _duration = pos;
          }
          if (_isLoading) _isLoading = false;
        });
      }
    }, onError: (Object error, StackTrace stackTrace) {
      _handleAudioStreamError(player);
    });

    _completeSub = player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _position = Duration.zero;
          _playerState = PlayerState.completed;
          _isLoading = false;
        });
        AudioCacheService().clearActivePlayer(player);
      }
    }, onError: (Object error, StackTrace stackTrace) {
      _handleAudioStreamError(player);
    });
  }

  void _handleAudioStreamError(AudioPlayer player) {
    AudioCacheService().clearActivePlayer(player);
    if (!mounted) return;
    setState(() {
      _playerState = PlayerState.stopped;
      _isLoading = false;
      _position = Duration.zero;
    });
  }

  @override
  void dispose() {
    final player = _player;
    if (player != null) {
      AudioCacheService().clearActivePlayer(player);
    }
    _stateSub?.cancel();
    _durationSub?.cancel();
    _positionSub?.cancel();
    _completeSub?.cancel();
    if (player != null) {
      unawaited(player.dispose().catchError((_) {}));
    }
    super.dispose();
  }

  Future<void> _togglePlayPause() async {
    if (_isLoading || !mounted) return;
    final player = _ensurePlayer();
    if (_playerState == PlayerState.playing) {
      try {
        await player.pause();
        AudioCacheService().clearActivePlayer(player);
        if (mounted) {
          setState(() {
            _playerState = PlayerState.paused;
            _isLoading = false;
          });
        }
      } catch (_) {
        _handleAudioStreamError(player);
      }
    } else {
      AudioCacheService().setActivePlayer(player);
      if (mounted) setState(() => _isLoading = true);
      try {
        if (_playerState == PlayerState.completed || (_duration > Duration.zero && _position >= _duration)) {
          await player.seek(Duration.zero);
          _position = Duration.zero;
          await player.resume();
        } else if (_playerState == PlayerState.paused) {
          await player.resume();
        } else {
          final source = await _resolveSource();
          await player.play(source);
        }
        await player.setPlaybackRate(_playbackSpeed);

        // Probe duration after starting
        final dur = await player.getDuration();
        if (dur != null && dur > Duration.zero && mounted) {
          setState(() => _duration = dur);
        }
      } catch (e) {
        try {
          await player.stop();
          final source = await _resolveSource();
          await player.play(source);
        } catch (_) {}
      } finally {
        if (mounted) {
          setState(() => _isLoading = false);
        }
      }
    }
  }

  Future<void> _toggleSpeed() async {
    double nextSpeed = 1.0;
    if (_playbackSpeed == 1.0) {
      nextSpeed = 1.5;
    } else if (_playbackSpeed == 1.5) {
      nextSpeed = 2.0;
    } else {
      nextSpeed = 1.0;
    }

    setState(() => _playbackSpeed = nextSpeed);
    try {
      await _player?.setPlaybackRate(nextSpeed);
    } catch (_) {}
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final isOutgoing = widget.isOutgoing;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final secondaryColor = isOutgoing
        ? Colors.white70
        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B));
    final sliderActiveColor = isOutgoing ? Colors.white : const Color(0xFF4162E3);
    final sliderInactiveColor = isOutgoing
        ? Colors.white.withValues(alpha: 0.32)
        : (isDark ? Colors.white24 : Colors.black12);

    // Use millisecond precision for silky-smooth progress tracking
    final totalMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
    final currentMs = _position.inMilliseconds.toDouble().clamp(0.0, totalMs);

    final isPlayingOrPaused = _playerState == PlayerState.playing ||
        _playerState == PlayerState.paused ||
        _position > Duration.zero;
    final durationLabel = isPlayingOrPaused
        ? _formatDuration(_position)
        : (_duration > Duration.zero ? _formatDuration(_duration) : '00:00');

    return SizedBox(
      width: 235,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Play / Pause button
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _togglePlayPause,
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: isOutgoing
                        ? Colors.white.withValues(alpha: 0.22)
                        : const Color(0xFF4162E3),
                    shape: BoxShape.circle,
                  ),
                  child: _isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          _playerState == PlayerState.playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                ),
              ),
              const SizedBox(width: 10),

              // Waveform + compact duration below
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    VoiceWaveformWidget(
                      progress: totalMs > 0 ? (currentMs / totalMs).clamp(0.0, 1.0) : 0.0,
                      seedKey: widget.audioUrl,
                      activeColor: sliderActiveColor,
                      inactiveColor: sliderInactiveColor,
                      height: 26,
                      onSeek: (ratio) async {
                        _isSeeking = true;
                        final targetMs = (ratio * totalMs).round();
                        setState(() {
                          _position = Duration(milliseconds: targetMs);
                        });
                        try {
                          await _player?.seek(Duration(milliseconds: targetMs));
                        } catch (_) {}
                        _isSeeking = false;
                      },
                    ),
                    const SizedBox(height: 3),
                    Text(
                      durationLabel,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: secondaryColor,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 8),

              // Speed pill (1x / 1.5x / 2x)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleSpeed,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: isOutgoing
                        ? Colors.white.withValues(alpha: 0.2)
                        : (isDark ? const Color(0xFF262930) : const Color(0xFFE2E8F0)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_playbackSpeed == 1.0 ? "1" : _playbackSpeed == 1.5 ? "1.5" : "2"}x',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: isOutgoing
                          ? Colors.white
                          : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155)),
                    ),
                  ),
                ),
              ),
            ],
          ),

          // AI Transcript if present
          if (widget.transcribedText != null && widget.transcribedText!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: isOutgoing
                    ? Colors.black.withValues(alpha: 0.14)
                    : (isDark ? const Color(0xFF202228) : const Color(0xFFF8FAFC)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                widget.transcribedText!,
                style: TextStyle(
                  fontSize: 11.5,
                  color: isOutgoing
                      ? Colors.white.withValues(alpha: 0.92)
                      : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B)),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
