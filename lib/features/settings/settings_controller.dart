import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/providers.dart';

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
