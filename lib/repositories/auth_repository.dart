import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/profile_model.dart';

/// Thin data-access layer for authentication. Nothing in here holds UI
/// state -- that's AuthCubit's job. This is what the UI-embedded Supabase
/// calls in the old login_screen.dart / main.dart's AuthWrapper got
/// consolidated into.
class AuthRepository {
  final _client = Supabase.instance.client;

  /// Returns the logged-in profile, or null if credentials don't match.
  /// Throws [AuthFailure] for specific, user-facing rejection reasons
  /// (account not found, wrong password, deactivated account) so the
  /// Cubit can show the right message without string-matching errors.
  Future<ProfileModel> login(String email, String password) async {
    final profileResponse = await _client
        .from('profiles')
        .select()
        .eq('email', email)
        .maybeSingle();

    if (profileResponse == null) {
      throw AuthFailure('User not found. Please contact administrator.');
    }

    final credResponse = await _client
        .from('employee_credentials')
        .select('plain_password')
        .eq('id', profileResponse['id'])
        .maybeSingle();

    if (credResponse == null) {
      throw AuthFailure(
        'Account not properly set up. Please contact administrator.',
      );
    }

    // TODO(security): plain_password is compared/stored in cleartext.
    // Recommend migrating to a hashed-password column + verification
    // (e.g. bcrypt) rather than a direct string comparison.
    if (credResponse['plain_password'] != password) {
      throw AuthFailure('Invalid password');
    }

    if (profileResponse['is_active'] == false) {
      throw AuthFailure(
        'This account has been deactivated. Please contact administrator.',
      );
    }

    // Best-effort: also establish a real Supabase Auth session so RLS
    // policies keyed to auth.uid() work. Non-fatal if it fails, since the
    // app doesn't otherwise depend on it today -- but see TODO(security)
    // in AuthCubit about this being a silent gap.
    try {
      await _client.auth.signInWithPassword(email: email, password: password);
    } catch (_) {
      // Intentionally ignored -- matches prior behavior.
    }

    final profile = ProfileModel.fromJson(profileResponse);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_id', profile.id);
    await prefs.setString('user_email', profile.email);
    await prefs.setString('user_role', profile.role);
    await prefs.setString('theme_preference', profile.themePreference);
    await prefs.setBool('special_theme_user', profile.specialThemeUser);
    await prefs.setBool('is_logged_in', true);

    await _client.from('audit_logs').insert({
      'action_type': 'LOGIN',
      'employee_id': profile.id,
    });

    return profile;
  }

  /// Restores a session from local prefs on app startup, if one exists.
  /// Returns null if there's no saved session or it's no longer valid.
  Future<ProfileModel?> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final isLoggedIn = prefs.getBool('is_logged_in') ?? false;
    final userId = prefs.getString('user_id');

    if (!isLoggedIn || userId == null) return null;

    try {
      final response = await _client
          .from('profiles')
          .select()
          .eq('id', userId)
          .single();

      final profile = ProfileModel.fromJson(response);
      await prefs.setString('user_role', profile.role);
      await prefs.setString('theme_preference', profile.themePreference);
      return profile;
    } catch (_) {
      await prefs.setBool('is_logged_in', false);
      return null;
    }
  }

  Future<void> logout() async {
    await _client.auth.signOut();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  }
}

/// User-facing auth rejection (wrong password, inactive account, etc.),
/// distinct from unexpected/network errors.
class AuthFailure implements Exception {
  final String message;
  AuthFailure(this.message);
  @override
  String toString() => message;
}
