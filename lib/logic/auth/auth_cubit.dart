import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dartz/dartz.dart';
import '../../core/error/failures.dart';
import '../../core/di/injection_container.dart';
import '../../core/network/websocket_client.dart';
import '../../core/services/push_notification_service.dart';
import '../../core/storage/secure_storage_service.dart';
import '../../core/utils/request_generation.dart';
import '../../data/models/user.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/conversation_repository.dart';
import 'auth_state.dart';

class AuthCubit extends Cubit<AuthState> {
  final IAuthRepository authRepo;
  final SecureStorageService storage;
  final ActionCableClient ws;
  final RequestGeneration _authRequests = RequestGeneration();
  Future<void> _accountSwitchQueue = Future<void>.value();

  StreamSubscription<void>? _expirySubscription;

  AuthCubit({
    required this.authRepo,
    required this.storage,
    required this.ws,
    Stream<void>? sessionExpired,
  }) : super(const AuthInitial()) {
    _expirySubscription = sessionExpired?.listen((_) => _expireSession());
  }

  void _expireSession() {
    if (isClosed || state is Unauthenticated) return;
    _authRequests.invalidate();
    ws.disconnect(clearSession: true);
    if (sl.isRegistered<IConversationRepository>()) {
      sl<IConversationRepository>().clearCache();
    }
    emit(const SessionExpired());
  }

  @override
  Future<void> close() async {
    await _expirySubscription?.cancel();
    return super.close();
  }

  User? get currentUser {
    if (state is Authenticated) {
      return (state as Authenticated).user;
    }
    return null;
  }

  Future<bool> restoreSession() async {
    final generation = _authRequests.begin();
    emit(const AuthLoading());
    final result = await authRepo.restoreSession();
    if (!_authRequests.isCurrent(generation) || isClosed) return false;

    return result.fold(
      (_) {
        emit(const Unauthenticated());
        return false;
      },
      (user) async {
        emit(Authenticated(user));
        final pubSubToken = user.pubsubToken ?? await storage.getPubSubToken();
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        if (pubSubToken != null) {
          await ws.connect(
            pubSubToken: pubSubToken,
            accountId: user.accountId,
            userId: user.id,
          );
        }
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        unawaited(PushNotificationService.registerDeviceToken());
        unawaited(_refreshProfileForGeneration(generation));
        return true;
      },
    );
  }

  Future<void> _refreshProfileForGeneration(int generation) async {
    try {
      final result = await authRepo.getProfile();
      if (!_authRequests.isCurrent(generation) || isClosed) return;
      result.fold((_) {}, (refreshed) {
        if (_authRequests.isCurrent(generation) && !isClosed) {
          emit(Authenticated(refreshed));
        }
      });
    } catch (_) {}
  }

  Future<bool> login({
    required String email,
    required String password,
    String? baseUrl,
  }) async {
    final generation = _authRequests.begin();
    emit(const AuthLoading());
    final result = await authRepo.signIn(
      email: email,
      password: password,
      baseUrl: baseUrl,
    );
    if (!_authRequests.isCurrent(generation) || isClosed) return false;

    return result.fold(
      (failure) {
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        emit(AuthError(failure.message));
        return false;
      },
      (user) async {
        if (sl.isRegistered<IConversationRepository>()) {
          sl<IConversationRepository>().clearCache();
        }
        await storage.saveActiveAccountId(user.accountId);
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        emit(Authenticated(user));

        final pubSubToken = user.pubsubToken ?? await storage.getPubSubToken();
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        if (pubSubToken != null) {
          await ws.connect(
            pubSubToken: pubSubToken,
            accountId: user.accountId,
            userId: user.id,
          );
        }

        // Register FCM device token
        unawaited(PushNotificationService.registerDeviceToken());

        return true;
      },
    );
  }

  Future<bool> loginWithGoogle(String idToken) async {
    final generation = _authRequests.begin();
    emit(const AuthLoading());
    final result = await authRepo.signInWithGoogle(idToken);
    if (!_authRequests.isCurrent(generation) || isClosed) return false;

    return result.fold(
      (failure) {
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        emit(AuthError(failure.message));
        return false;
      },
      (user) async {
        if (sl.isRegistered<IConversationRepository>()) {
          sl<IConversationRepository>().clearCache();
        }
        await storage.saveActiveAccountId(user.accountId);
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        emit(Authenticated(user));
        unawaited(_refreshProfileForGeneration(generation));

        final pubSubToken = user.pubsubToken ?? await storage.getPubSubToken();
        if (!_authRequests.isCurrent(generation) || isClosed) return false;
        if (pubSubToken != null) {
          await ws.connect(
            pubSubToken: pubSubToken,
            accountId: user.accountId,
            userId: user.id,
          );
        }

        // Register FCM device token
        unawaited(PushNotificationService.registerDeviceToken());

        return true;
      },
    );
  }

  Future<void> switchAccount(int accountId) async {
    final generation = _authRequests.begin();
    final next = _accountSwitchQueue.then(
      (_) => _switchAccount(accountId, generation),
    );
    _accountSwitchQueue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _switchAccount(int accountId, int generation) async {
    if (!_authRequests.isCurrent(generation) || isClosed) return;
    final currentAccounts = currentUser?.accounts ?? [];
    await storage.saveActiveAccountId(accountId);
    if (!_authRequests.isCurrent(generation) || isClosed) return;
    if (sl.isRegistered<IConversationRepository>()) {
      sl<IConversationRepository>().clearCache();
    }

    final result = await authRepo.setActiveAccount(accountId);
    if (!_authRequests.isCurrent(generation) || isClosed) return;
    await result.fold(
      (failure) async {
        final user = currentUser;
        if (user != null && _authRequests.isCurrent(generation) && !isClosed) {
          final switchedUser = user.copyWith(accountId: accountId);
          emit(Authenticated(switchedUser));
          await _syncWebSocket(switchedUser, generation);
        }
      },
      (_) async {
        final profileResult = await authRepo.getProfile();
        if (!_authRequests.isCurrent(generation) || isClosed) return;
        await profileResult.fold(
          (_) async {
            final user = currentUser;
            if (user != null &&
                _authRequests.isCurrent(generation) &&
                !isClosed) {
              final switchedUser = user.copyWith(accountId: accountId);
              emit(Authenticated(switchedUser));
              await _syncWebSocket(switchedUser, generation);
            }
          },
          (refreshed) async {
            final finalUser =
                (refreshed.accounts.isEmpty && currentAccounts.isNotEmpty
                        ? refreshed.copyWith(accounts: currentAccounts)
                        : refreshed)
                    .copyWith(accountId: accountId);
            if (!_authRequests.isCurrent(generation) || isClosed) return;
            emit(Authenticated(finalUser));
            await _syncWebSocket(finalUser, generation);
          },
        );
      },
    );
  }

  Future<void> _syncWebSocket(User user, int generation) async {
    final pubSubToken = user.pubsubToken ?? await storage.getPubSubToken();
    if (!_authRequests.isCurrent(generation) || isClosed) return;
    ws.disconnect();
    if (pubSubToken != null) {
      await ws.connect(
        pubSubToken: pubSubToken,
        accountId: user.accountId,
        userId: user.id,
      );
    }
  }

  Future<Either<Failure, User>> updateProfile({
    String? name,
    String? displayName,
    String? email,
  }) async {
    final generation = _authRequests.current;
    final result = await authRepo.updateProfile(
      name: name,
      displayName: displayName,
      email: email,
    );

    return result.fold((failure) => Left(failure), (updatedUser) {
      if (!isClosed &&
          _authRequests.isCurrent(generation) &&
          currentUser != null) {
        emit(Authenticated(updatedUser));
      }
      return Right(updatedUser);
    });
  }

  Future<Either<Failure, void>> updateAvailability(
    String availability, {
    int? breakDurationMinutes,
  }) async {
    if (state is! Authenticated) {
      return const Left(ServerFailure('المستخدم غير مسجل'));
    }
    final generation = _authRequests.current;
    final current = (state as Authenticated).user;
    final isBreak = availability == 'break' || availability == 'on_break';
    final apiStatus = isBreak ? 'break' : availability;

    final breakEndsAt = (isBreak && breakDurationMinutes != null)
        ? DateTime.now().add(
            Duration(minutes: breakDurationMinutes.clamp(1, 120)),
          )
        : null;

    final updatedAccounts = current.accounts.map((a) {
      if (a.id == current.accountId) {
        return a.copyWith(
          breakEndsAt: breakEndsAt,
          availabilityStatus: apiStatus,
        );
      }
      return a;
    }).toList();

    final updatedUser = current.copyWith(
      availabilityStatus: apiStatus,
      accounts: updatedAccounts,
    );

    // Immediately update state so UI responds without delay
    emit(Authenticated(updatedUser));

    // Persist to local storage
    final savedUserMap = await storage.getUserData();
    if (savedUserMap != null) {
      savedUserMap['availability_status'] = apiStatus;
      savedUserMap['availability'] = apiStatus;
      if (breakEndsAt != null) {
        savedUserMap['break_ends_at'] = breakEndsAt.toIso8601String();
      } else {
        savedUserMap.remove('break_ends_at');
      }
      await storage.saveUserData(savedUserMap);
    }

    final result = await authRepo.updateAvailability(
      status: apiStatus,
      breakDurationMinutes: breakDurationMinutes,
      accountId: current.accountId,
    );

    return result.fold(
      (failure) {
        // Rollback on failure
        if (!isClosed && _authRequests.isCurrent(generation)) {
          emit(Authenticated(current));
        }
        return Left(failure);
      },
      (_) async {
        // Silently sync latest from GET /api/v1/profile
        if (!isClosed && _authRequests.isCurrent(generation)) {
          await _refreshProfileForGeneration(generation);
        }
        return const Right(null);
      },
    );
  }

  Future<void> endBreakEarly() async {
    await updateAvailability('online');
  }

  Future<void> refreshProfile() async {
    if (!isClosed && currentUser != null) {
      await _refreshProfileForGeneration(_authRequests.current);
    }
  }

  Future<Either<Failure, void>> resetPassword(String email) async {
    return await authRepo.resetPassword(email);
  }

  Future<void> logout() async {
    _authRequests.invalidate();
    ws.disconnect(clearSession: true);
    emit(const Unauthenticated());
    unawaited(PushNotificationService.unregisterDeviceToken());
    await authRepo.signOut();
    if (sl.isRegistered<IConversationRepository>()) {
      sl<IConversationRepository>().clearCache();
    }
  }
}
