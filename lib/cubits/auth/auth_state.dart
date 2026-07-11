import 'package:equatable/equatable.dart';
import '../../models/profile_model.dart';

abstract class AuthState extends Equatable {
  const AuthState();
  @override
  List<Object?> get props => [];
}

/// App just started, still checking for a saved session.
class AuthLoading extends AuthState {
  const AuthLoading();
}

/// No valid session -- show the login screen.
class AuthUnauthenticated extends AuthState {
  final String? errorMessage;
  const AuthUnauthenticated({this.errorMessage});
  @override
  List<Object?> get props => [errorMessage];
}

/// Login form submitted, waiting on the network.
class AuthSubmitting extends AuthState {
  const AuthSubmitting();
}

/// Logged in, and the profile requires a mandatory password change
/// before reaching a dashboard.
class AuthMustChangePassword extends AuthState {
  final ProfileModel profile;
  const AuthMustChangePassword(this.profile);
  @override
  List<Object?> get props => [profile];
}

/// Fully logged in and ready to route to the correct dashboard.
class AuthAuthenticated extends AuthState {
  final ProfileModel profile;
  const AuthAuthenticated(this.profile);
  @override
  List<Object?> get props => [profile];
}
