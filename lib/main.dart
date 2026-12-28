import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:message_pro/core/localization/app_localizations.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:message_pro/firebase_options.dart';
import 'core/config/app_config.dart';
import 'core/constants/app_theme.dart';
import 'core/di/injection_container.dart';
import 'core/network/websocket_client.dart';
import 'core/services/network_status_service.dart';
import 'core/services/push_notification_service.dart';
import 'core/services/sound_service.dart';
import 'core/services/performance_service.dart';
import 'core/storage/local_cache_service.dart';
import 'ui/widgets/connectivity_banner.dart';
import 'ui/widgets/session_guard.dart';
import 'logic/auth/auth_cubit.dart';
import 'logic/conversation/conversation_cubit.dart';
import 'logic/notification/notification_cubit.dart';
import 'logic/settings/settings_cubit.dart';
import 'logic/settings/settings_state.dart';
import 'logic/shorebird/shorebird_cubit.dart';
import 'logic/contacts/contacts_cubit.dart';
import 'core/utils/app_bloc_observer.dart';
import 'ui/screens/splash/splash_screen.dart';

bool _isRecoverableOperationalError(Object error) {
  if (error is SocketException || error is HttpException) return true;
  final message = error.toString();
  return message.contains('AndroidAudioError') ||
      message.contains('MEDIA_ERROR_SERVER_DIED') ||
      message.contains('camera_access_denied') ||
      message.contains('HTTP request failed, statusCode:') ||
      message.contains('NetworkImage') ||
      message.contains('string is not well-formed UTF-16');
}

void _recordFlutterError(FlutterErrorDetails details) {
  final error = details.exception;
  unawaited(
    FirebaseCrashlytics.instance.recordError(
      error,
      details.stack ?? StackTrace.current,
      fatal: !_isRecoverableOperationalError(error),
      reason: details.context?.toDescription(),
    ),
  );
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    FlutterError.onError = _recordFlutterError;
    PlatformDispatcher.instance.onError = (error, stackTrace) {
      unawaited(
        FirebaseCrashlytics.instance.recordError(
          error,
          stackTrace,
          fatal: !_isRecoverableOperationalError(error),
        ),
      );
      return true;
    };
    await PerformanceService.initialize();
    PerformanceService.startTrace('app_startup');
  } catch (e) {
    debugPrint('[Firebase] Init error: $e');
  }
  Bloc.observer = AppBlocObserver();
  await LocalCacheService.init();
  await initDI();
  sl<NetworkStatusService>().start();
  await SoundService().init();

  try {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    await PushNotificationService.initialize();
  } catch (e) {
    debugPrint('[PushNotification] Init error: $e');
  }

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(const MessageProApp());
}

class MessageProApp extends StatefulWidget {
  const MessageProApp({super.key});

  @override
  State<MessageProApp> createState() => _MessageProAppState();
}

class _MessageProAppState extends State<MessageProApp>
    with WidgetsBindingObserver {
  bool _startupTraceStopped = false;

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
    if (state == AppLifecycleState.resumed &&
        sl.isRegistered<ActionCableClient>()) {
      sl<ActionCableClient>().ensureConnected();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_startupTraceStopped) {
      _startupTraceStopped = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PerformanceService.stopTrace('app_startup');
      });
    }
    return MultiBlocProvider(
      providers: [
        BlocProvider<SettingsCubit>(create: (_) => sl<SettingsCubit>()),
        BlocProvider<AuthCubit>(create: (_) => sl<AuthCubit>()),
        BlocProvider<ConversationCubit>(create: (_) => sl<ConversationCubit>()),
        BlocProvider<NotificationCubit>(create: (_) => sl<NotificationCubit>()),
        BlocProvider<ShorebirdCubit>(create: (_) => sl<ShorebirdCubit>()),
        BlocProvider<ContactsCubit>(
          create: (_) => sl<ContactsCubit>()..fetchContacts(),
        ),
      ],
      child: ScreenUtilInit(
        designSize: const Size(390, 844),
        minTextAdapt: true,
        splitScreenMode: true,
        builder: (context, child) {
          return BlocBuilder<SettingsCubit, SettingsState>(
            buildWhen: (previous, current) =>
                previous.themeMode != current.themeMode ||
                previous.locale != current.locale,
            builder: (context, settingsState) {
              return MaterialApp(
                navigatorKey: PushNotificationService.navigatorKey,
                title: AppConfig.appName,
                debugShowCheckedModeBanner: false,
                theme: AppTheme.lightTheme(settingsState.locale),
                darkTheme: AppTheme.darkTheme(settingsState.locale),
                themeMode: settingsState.themeMode,
                locale: settingsState.locale,
                supportedLocales: const [Locale('ar'), Locale('en')],
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                builder: (context, navChild) {
                  return SessionGuard(
                    navigatorKey: PushNotificationService.navigatorKey,
                    child: Column(
                      children: [
                        ConnectivityBanner(service: sl<NetworkStatusService>()),
                        Expanded(child: navChild ?? const SizedBox.shrink()),
                      ],
                    ),
                  );
                },
                home: child,
              );
            },
          );
        },
        child: const SplashScreen(),
      ),
    );
  }
}
