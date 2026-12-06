import 'package:hive/hive.dart';

class FlowlySettingsKeys {
  static const themeMode = 'settings.themeMode'; // 'system' | 'light' | 'dark'
  static const ttsMuted = 'settings.ttsMuted';
  static const backgroundNoise = 'settings.backgroundNoise';
  static const breathingIntro = 'settings.breathingIntro';
  static const restSince = 'settings.restSince'; // 'yyyy-mm-dd' or absent
  static const restRanges = 'settings.restRanges'; // ['yyyy-mm-dd..yyyy-mm-dd']
}

abstract class SettingsRepository {
  String themeMode();
  Future<void> setThemeMode(String mode);
  bool ttsMuted();
  Future<void> setTtsMuted(bool muted);

  /// On/off preference; off unless stored.
  bool flag(String key);
  Future<void> setFlag(String key, bool value);

  /// Day Rest mode was switched on, or null when not resting.
  String? restSince();
  Future<void> setRestSince(String? day);

  /// Finished rest periods as `start..end` day strings.
  List<String> restRanges();
  Future<void> setRestRanges(List<String> ranges);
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

  @override
  bool flag(String key) => (_box.get(key) as bool?) ?? false;

  @override
  Future<void> setFlag(String key, bool value) => _box.put(key, value);

  @override
  String? restSince() => _box.get(FlowlySettingsKeys.restSince) as String?;

  @override
  Future<void> setRestSince(String? day) => day == null
      ? _box.delete(FlowlySettingsKeys.restSince)
      : _box.put(FlowlySettingsKeys.restSince, day);

  @override
  List<String> restRanges() =>
      ((_box.get(FlowlySettingsKeys.restRanges) as List?) ?? const [])
          .cast<String>();

  @override
  Future<void> setRestRanges(List<String> ranges) =>
      _box.put(FlowlySettingsKeys.restRanges, ranges);
}
