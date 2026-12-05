import 'package:hive/hive.dart';

class FlowlySettingsKeys {
  static const themeMode = 'settings.themeMode'; // 'system' | 'light' | 'dark'
  static const ttsMuted = 'settings.ttsMuted';
}

abstract class SettingsRepository {
  String themeMode();
  Future<void> setThemeMode(String mode);
  bool ttsMuted();
  Future<void> setTtsMuted(bool muted);
}

class HiveSettingsRepository implements SettingsRepository {
  const HiveSettingsRepository(this._box);

  final Box<dynamic> _box;

  @override
  String themeMode() =>
      (_box.get(FlowlySettingsKeys.themeMode) as String?) ?? 'system';

  @override
  Future<void> setThemeMode(String mode) =>
      _box.put(FlowlySettingsKeys.themeMode, mode);

  @override
  // TTS is off by default (unmuted/enabled), per product requirement; the
  // Settings screen lets the user mute it.
  bool ttsMuted() => (_box.get(FlowlySettingsKeys.ttsMuted) as bool?) ?? false;

  @override
  Future<void> setTtsMuted(bool muted) =>
      _box.put(FlowlySettingsKeys.ttsMuted, muted);
}
