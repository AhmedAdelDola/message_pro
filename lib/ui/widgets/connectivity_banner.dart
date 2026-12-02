import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/services/network_status_service.dart';

/// Global animated banner shown at the top of the app when internet
/// connectivity drops or ActionCable is reconnecting.
class ConnectivityBanner extends StatefulWidget {
  final NetworkStatusService service;

  const ConnectivityBanner({
    super.key,
    required this.service,
  });

  @override
  State<ConnectivityBanner> createState() => _ConnectivityBannerState();
}

class _ConnectivityBannerState extends State<ConnectivityBanner> {
  late NetworkConnectionState _state;
  bool _showBackOnline = false;
  StreamSubscription<NetworkConnectionState>? _sub;
  Timer? _backOnlineTimer;

  @override
  void initState() {
    super.initState();
    _state = widget.service.currentState;
    _sub = widget.service.statusStream.listen((next) {
      if (!mounted) return;
      final wasDisconnected = _state != NetworkConnectionState.online;
      if (next == NetworkConnectionState.online && wasDisconnected) {
        _backOnlineTimer?.cancel();
        setState(() {
          _state = next;
          _showBackOnline = true;
        });
        _backOnlineTimer = Timer(const Duration(seconds: 2), () {
          if (mounted) {
            setState(() => _showBackOnline = false);
          }
        });
      } else {
        if (next != NetworkConnectionState.online) {
          _backOnlineTimer?.cancel();
          _showBackOnline = false;
        }
        setState(() => _state = next);
      }
    });
  }

  @override
  void dispose() {
    _backOnlineTimer?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _state != NetworkConnectionState.online || _showBackOnline;
    final isArabic = Localizations.maybeLocaleOf(context)?.languageCode == 'ar';

    final Color bgColor;
    final IconData icon;
    final String text;
    final bool showSpinner;

    if (_showBackOnline && _state == NetworkConnectionState.online) {
      bgColor = const Color(0xFF16A34A);
      icon = Icons.wifi_rounded;
      text = isArabic ? 'تم استعادة الاتصال' : 'Back online';
      showSpinner = false;
    } else if (_state == NetworkConnectionState.offline) {
      bgColor = const Color(0xFFDC2626);
      icon = Icons.wifi_off_rounded;
      text = isArabic
          ? 'لا يوجد اتصال بالإنترنت • جاري إعادة المحاولة...'
          : 'No internet connection • Retrying...';
      showSpinner = false;
    } else {
      bgColor = const Color(0xFFD97706);
      icon = Icons.sync_rounded;
      text = isArabic ? 'جاري إعادة الاتصال...' : 'Reconnecting...';
      showSpinner = true;
    }

    return Material(
      type: MaterialType.transparency,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        child: visible
            ? Container(
                width: double.infinity,
                color: bgColor,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (showSpinner)
                          const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        else
                          Icon(icon, size: 15, color: Colors.white),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}
