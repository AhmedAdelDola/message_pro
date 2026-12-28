import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../logic/auth/auth_cubit.dart';
import '../../logic/auth/auth_state.dart';
import '../screens/auth/login_screen.dart';

/// Sits above the root navigator so a chat, dialog or nested screen cannot
/// keep a protected route reachable after expiration.
class SessionGuard extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  const SessionGuard({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  @override
  State<SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends State<SessionGuard>
    with WidgetsBindingObserver {
  bool _checking = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _checking) return;
    final auth = context.read<AuthCubit>();
    if (auth.currentUser == null) return;
    _checking = true;
    unawaited(auth.refreshProfile().whenComplete(() => _checking = false));
  }

  @override
  Widget build(BuildContext context) => BlocListener<AuthCubit, AuthState>(
    listenWhen: (_, next) => next is SessionExpired,
    listener: (context, state) {
      final navigator = widget.navigatorKey.currentState;
      if (navigator == null) return;
      final ar = Localizations.localeOf(context).languageCode == 'ar';
      navigator.pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
        (_) => false,
      );
      ScaffoldMessenger.maybeOf(context)
        ?..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              ar
                  ? 'انتهت جلستك. سجّل الدخول من جديد.'
                  : 'Your session expired. Please sign in again.',
            ),
          ),
        );
    },
    child: widget.child,
  );
}
