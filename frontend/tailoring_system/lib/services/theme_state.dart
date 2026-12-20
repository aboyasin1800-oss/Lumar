import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/environment_config.dart';

enum AppThemePreference { light, dark, system }

class ThemeState extends ChangeNotifier {
  static final _storageKey =
      EnvironmentConfig.storageKey('theme_preference');
  final _storage = const FlutterSecureStorage();
  AppThemePreference _preference = AppThemePreference.system;
  bool initialized = false;
  bool _disposed = false;

  AppThemePreference get preference => _preference;
  ThemeMode get themeMode => switch (_preference) {
    AppThemePreference.light => ThemeMode.light,
    AppThemePreference.dark => ThemeMode.dark,
    AppThemePreference.system => ThemeMode.system,
  };

  void _notifyIfActive() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> initialize() async {
    final savedValue = await _storage.read(key: _storageKey);
    if (_disposed) return;
    _preference = switch (savedValue) {
      'light' => AppThemePreference.light,
      'dark' => AppThemePreference.dark,
      _ => AppThemePreference.system,
    };
    initialized = true;
    _notifyIfActive();
  }

  Future<void> setPreference(AppThemePreference value) async {
    if (_disposed || _preference == value) return;
    _preference = value;
    await _storage.write(key: _storageKey, value: value.name);
    _notifyIfActive();
  }
}
