import 'package:flowly/data/repositories/settings_repository.dart';

/// In-memory [SettingsRepository] for widget tests.
class MemorySettingsRepository implements SettingsRepository {
  MemorySettingsRepository({Map<String, bool>? flags, this.muted = true})
    : _flags = {...?flags};

  final Map<String, bool> _flags;
  String _themeMode = 'system';

  /// Voice off by default so tests never touch the TTS plugin.
  bool muted;
  String? _restSince;
  List<String> _restRanges = [];

  @override
  String themeMode() => _themeMode;

  @override
  Future<void> setThemeMode(String mode) async => _themeMode = mode;

  @override
  bool ttsMuted() => muted;

  @override
  Future<void> setTtsMuted(bool value) async => muted = value;

  @override
  bool flag(String key) => _flags[key] ?? false;

  @override
  Future<void> setFlag(String key, bool value) async => _flags[key] = value;

  @override
  String? restSince() => _restSince;

  @override
  Future<void> setRestSince(String? day) async => _restSince = day;

  @override
  List<String> restRanges() => _restRanges;

  @override
  Future<void> setRestRanges(List<String> ranges) async => _restRanges = ranges;
}
