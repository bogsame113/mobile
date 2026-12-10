import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:veryfyd/data/models/auth_models.dart';
import 'package:veryfyd/features/connection/blocked_users_store.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../shared/media/feed_video_controller_cache.dart';
import 'auth_event.dart';
import 'auth_state.dart';

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthRepository _authRepository;
  final Future<void> Function()? _beforeLogout;

  AuthBloc({
    required AuthRepository authRepository,
    Future<void> Function()? beforeLogout,
  }) : _authRepository = authRepository,
       _beforeLogout = beforeLogout,
       super(AuthInitialState()) {
    on<AuthLoginEvent>(_onLogin);
    on<AuthReactivateRequested>(_onReactivate);
    on<AuthLogoutEvent>(_onLogout);
    on<AuthCheckStatusEvent>(_onCheckStatus);
  }

  Future<void> _onLogin(AuthLoginEvent event, Emitter<AuthState> emit) async {
    // Before the repository call, so a previous account's session blocks
    // never carry over and hide this one's content (ticket 2170).
    BlockedUsersStore.instance.reset();
    // Feed widgets torn down by the previous logout park their controllers
    // after the repository cleared the pool; never hand them to this account.
    FeedVideoControllerCache.clear();
    emit(AuthLoadingState());
    try {
      final success = await _authRepository.login(event.email, event.password);
      if (success) {
        await _emitAuthenticated(emit);
      } else {
        emit(const AuthErrorState(message: 'Login failed', statusCode: 401));
      }
    } on AccountDeactivatedException catch (e) {
      // Correct credentials on a deactivated account. Hand the single-use token
      // to the UI so it can offer reactivation; it stays in memory only.
      emit(
        AuthAccountDeactivatedState(
          reactivationToken: e.reactivationToken,
          message: e.message,
        ),
      );
    } on AuthException catch (e) {
      emit(AuthErrorState(message: e.message, statusCode: e.statusCode));
    } catch (e) {
      emit(AuthErrorState(message: e.toString()));
    }
  }

  Future<void> _onReactivate(AuthReactivateRequested event, Emitter<AuthState> emit) async {
    // Before the repository call, so a previous account's session blocks
    // never carry over and hide this one's content (ticket 2170).
    BlockedUsersStore.instance.reset();
    FeedVideoControllerCache.clear();
    emit(AuthLoadingState());
    try {
      final success = await _authRepository.reactivateAccount(event.reactivationToken);
      if (success) {
        // The session is stored and the account is active again. Hydrate
        // capabilities, but a transient (non-401) validation blip must not
        // bounce a now-reactivated user back to login — stay authenticated with
        // cached capabilities, mirroring AuthCheckStatus's resilience contract.
        try {
          await _emitAuthenticated(emit);
        } on AuthException catch (e) {
          if (e.statusCode == 401) {
            rethrow;
          }
          emit(AuthAuthenticatedState(capabilities: await _authRepository.getStoredCapabilities()));
        }
      } else {
        emit(
          const AuthReactivationFailedState(
            message: 'Reactivation could not complete. Please sign in again.',
          ),
        );
      }
    } on AuthException catch (e) {
      // Expired / already-used token (or a transient failure): surface the
      // message and let the UI route back to login for a fresh token.
      emit(AuthReactivationFailedState(message: e.message));
    } catch (e) {
      emit(AuthReactivationFailedState(message: e.toString()));
    }
  }

  Future<void> _emitAuthenticated(Emitter<AuthState> emit) async {
    final validationResponse = await _authRepository.validateStoredToken();
    emit(
      AuthAuthenticatedState(
        capabilities: validationResponse?.capabilities ?? const AuthCapabilities(),
        userLevel: (validationResponse?.rawData['user_level'] as num?)?.toInt() ?? 1,
      ),
    );
  }

  Future<void> _onLogout(AuthLogoutEvent event, Emitter<AuthState> emit) async {
    emit(AuthLoadingState());
    try {
      // Push-token deactivation is best effort, but must run while the access
      // token is still available. It is bounded so an offline notification
      // service cannot keep the user signed in.
      try {
        await _beforeLogout?.call().timeout(const Duration(seconds: 2));
      } catch (_) {
        // Continue with logout even if push cleanup is unavailable.
      }
      await _authRepository.logout();
      // Only after the repository call succeeds: a failed logout keeps the
      // session (and its blocks) live, and the next sign-in resets the store
      // anyway via _onLogin/_onReactivate (ticket 2170).
      BlockedUsersStore.instance.reset();
      emit(AuthUnauthenticatedState());
    } catch (e) {
      emit(AuthErrorState(message: e.toString()));
    }
  }

  Future<void> _onCheckStatus(AuthCheckStatusEvent event, Emitter<AuthState> emit) async {
    emit(AuthLoadingState());
    try {
      final validationResponse = await _authRepository.validateStoredToken();
      if (validationResponse?.isValid == true) {
        emit(
          AuthAuthenticatedState(
            capabilities: validationResponse?.capabilities ?? const AuthCapabilities(),
            userLevel: (validationResponse?.rawData['user_level'] as num?)?.toInt() ?? 1,
          ),
        );
      } else {
        emit(AuthUnauthenticatedState());
      }
    } on AuthException catch (e) {
      if (e.statusCode == 401) {
        // Token genuinely rejected — the repository has already cleared storage.
        emit(AuthUnauthenticatedState());
      } else {
        // Transient failure (timeout / offline / 5xx) on a token the server did
        // NOT reject. Reaching here means a stored token existed (an absent one
        // returns null rather than throwing), so keep the returning user signed
        // in with cached capabilities instead of bouncing them to login.
        emit(AuthAuthenticatedState(capabilities: await _authRepository.getStoredCapabilities()));
      }
    } catch (e) {
      // Unknown failure (e.g. local storage momentarily unavailable). Stay
      // conservative rather than risk a false "logged in" with no session.
      emit(AuthUnauthenticatedState());
    }
  }
}
