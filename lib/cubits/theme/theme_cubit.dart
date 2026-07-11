import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Single source of truth for the app's theme.
///
/// Replaces the old `_MyAppState.toggleTheme` / `appKey.currentState` pattern
/// (which never actually worked -- `appKey` was never defined anywhere).
/// Any widget can flip the theme instantly with:
///   context.read<ThemeCubit>().setTheme('dark');
class ThemeCubit extends Cubit<ThemeMode> {
  ThemeCubit() : super(ThemeMode.light);

  static const _prefsKey = 'theme_preference';

  /// Call once at startup to restore whatever the user had last time.
  Future<void> loadSavedPreference() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefsKey) ?? 'light';
    emit(saved == 'dark' ? ThemeMode.dark : ThemeMode.light);
  }

  /// Applies immediately and persists locally. Callers that also need to
  /// persist to the user's profile in Supabase (theme_settings_screen,
  /// admin_dashboard's quick-toggle) should do that themselves and then
  /// call this to reflect it on-screen.
  Future<void> setTheme(String preference) async {
    emit(preference == 'dark' ? ThemeMode.dark : ThemeMode.light);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, preference);
  }

  bool get isDark => state == ThemeMode.dark;

  String get asString => isDark ? 'dark' : 'light';
}
