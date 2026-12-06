import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/providers.dart';
import '../../data/repositories/settings_repository.dart';

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() =>
      _fromStored(ref.read(settingsRepositoryProvider).themeMode());

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    await ref.read(settingsRepositoryProvider).setThemeMode(_toStored(mode));
  }
}

final ttsMutedProvider = NotifierProvider<TtsMutedController, bool>(
  TtsMutedController.new,
);

class TtsMutedController extends Notifier<bool> {
  @override
  bool build() => ref.read(settingsRepositoryProvider).ttsMuted();

  Future<void> setMuted(bool muted) async {
    state = muted;
    await ref.read(settingsRepositoryProvider).setTtsMuted(muted);
  }
}

/// One on/off preference stored under [key].
class FlagController extends Notifier<bool> {
  FlagController(this.key);

  final String key;

  @override
  bool build() => ref.read(settingsRepositoryProvider).flag(key);

  Future<void> set(bool value) async {
    state = value;
    await ref.read(settingsRepositoryProvider).setFlag(key, value);
  }
}

final backgroundNoiseProvider = NotifierProvider<FlagController, bool>(
  () => FlagController(FlowlySettingsKeys.backgroundNoise),
);

final breathingIntroProvider = NotifierProvider<FlagController, bool>(
  () => FlagController(FlowlySettingsKeys.breathingIntro),
);

/// Rest mode: streaks pause while [RestState.since] is set; finished rest
/// periods are kept in [RestState.ranges] so past days stay excused.
class RestState {
  const RestState({this.since, this.ranges = const []});

  final DateTime? since;
  final List<(DateTime, DateTime)> ranges;

  bool get resting => since != null;
}

final restModeProvider = NotifierProvider<RestModeController, RestState>(
  RestModeController.new,
);

class RestModeController extends Notifier<RestState> {
  @override
  RestState build() {
    final repo = ref.read(settingsRepositoryProvider);
    final since = repo.restSince();
    return RestState(
      since: since == null ? null : DateTime.tryParse(since),
      ranges: [for (final raw in repo.restRanges()) ?_parseRange(raw)],
    );
  }

  Future<void> setResting(bool resting, {DateTime? today}) async {
    final repo = ref.read(settingsRepositoryProvider);
    final day = _dayOnly(today ?? DateTime.now());
    if (resting == state.resting) return;
    if (resting) {
      await repo.setRestSince(_dayKey(day));
      state = RestState(since: day, ranges: state.ranges);
      return;
    }
    final ranges = [...state.ranges, (state.since!, day)];
    await repo.setRestRanges([
      for (final (start, end) in ranges) '${_dayKey(start)}..${_dayKey(end)}',
    ]);
    await repo.setRestSince(null);
    state = RestState(ranges: ranges);
  }
}

(DateTime, DateTime)? _parseRange(String raw) {
  final parts = raw.split('..');
  if (parts.length != 2) return null;
  final start = DateTime.tryParse(parts[0]);
  final end = DateTime.tryParse(parts[1]);
  return start == null || end == null ? null : (start, end);
}

DateTime _dayOnly(DateTime t) => DateTime(t.year, t.month, t.day);

String _dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

ThemeMode _fromStored(String value) => switch (value) {
  'light' => ThemeMode.light,
  'dark' => ThemeMode.dark,
  _ => ThemeMode.system,
};

String _toStored(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => 'system',
};
