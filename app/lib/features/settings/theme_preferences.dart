import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemePreferences extends ValueNotifier<ThemeMode> {
  ThemePreferences([super.value = ThemeMode.system]);

  static const _key = 'icare.theme_mode';

  ThemeMode get mode => value;

  static Future<ThemeMode> loadMode() async {
    try {
      final stored = await SharedPreferencesAsync().getString(_key);
      return ThemeMode.values.asNameMap()[stored] ?? ThemeMode.system;
    } on Exception {
      return ThemeMode.system;
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == value) return;
    await SharedPreferencesAsync().setString(_key, mode.name);
    value = mode;
  }
}

class ThemePreferencesScope extends InheritedNotifier<ThemePreferences> {
  const ThemePreferencesScope({
    super.key,
    required ThemePreferences preferences,
    required super.child,
  }) : super(notifier: preferences);

  static ThemePreferences? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ThemePreferencesScope>()
      ?.notifier;
}
