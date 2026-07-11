import 'package:flutter_bloc/flutter_bloc.dart';
import '../../models/profile_model.dart';
import '../../repositories/auth_repository.dart';
import 'auth_state.dart';

class AuthCubit extends Cubit<AuthState> {
  final AuthRepository _repository;

  AuthCubit({AuthRepository? repository})
    : _repository = repository ?? AuthRepository(),
      super(const AuthLoading());

  /// Call once at app startup (replaces main.dart's old
  /// `_AuthWrapperState._checkAuth`).
  Future<void> checkSavedSession() async {
    emit(const AuthLoading());
    final profile = await _repository.restoreSession();
    if (profile == null) {
      emit(const AuthUnauthenticated());
    } else if (profile.mustChangePassword) {
      emit(AuthMustChangePassword(profile));
    } else {
      emit(AuthAuthenticated(profile));
    }
  }

  Future<void> login(String email, String password) async {
    emit(const AuthSubmitting());
    try {
      final profile = await _repository.login(email, password);
      if (profile.mustChangePassword) {
        emit(AuthMustChangePassword(profile));
      } else {
        emit(AuthAuthenticated(profile));
      }
    } on AuthFailure catch (e) {
      emit(AuthUnauthenticated(errorMessage: e.message));
    } catch (e) {
      emit(AuthUnauthenticated(errorMessage: 'An error occurred: $e'));
    }
  }

  /// Call after a successful mandatory password change to proceed to the
  /// correct dashboard without forcing a fresh login.
  void completePasswordChange(ProfileModel profile) {
    emit(AuthAuthenticated(profile));
  }

  Future<void> logout() async {
    await _repository.logout();
    emit(const AuthUnauthenticated());
  }
}
