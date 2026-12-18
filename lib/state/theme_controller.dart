import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Theme state — same storage key as the web app ("chord-app-theme"),
/// default dark like the web ThemeProvider.
class ThemeController extends ChangeNotifier {
  static const storageKey = 'chord-app-theme';
  ThemeMode _mode = ThemeMode.dark;
  ThemeMode get mode => _mode;
  bool get isDark => _mode == ThemeMode.dark;

  ThemeController() {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(storageKey);
    if (stored == 'light') {
      _mode = ThemeMode.light;
    } else {
      _mode = ThemeMode.dark; // default, matches web defaultTheme="dark"
    }
    notifyListeners();
  }

  Future<void> toggle() async {
    _mode = _mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, _mode == ThemeMode.dark ? 'dark' : 'light');
  }

  Future<void> setMode(ThemeMode mode) async {
    _mode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, mode == ThemeMode.dark ? 'dark' : 'light');
  }
}
