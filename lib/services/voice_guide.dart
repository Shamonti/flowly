import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/runner/runner_models.dart';
import '../features/settings/settings_controller.dart';

/// Speaks each step as it starts. Uses the device's own TTS engine; nothing
/// leaves the phone.
abstract class VoiceGuide {
  Future<void> announce(RunnerStep step);
  Future<void> stop();
}

final voiceGuideProvider = Provider<VoiceGuide>((ref) {
  return ref.watch(ttsMutedProvider) ? SilentVoiceGuide() : TtsVoiceGuide();
});

class SilentVoiceGuide implements VoiceGuide {
  @override
  Future<void> announce(RunnerStep step) async {}

  @override
  Future<void> stop() async {}
}

/// Android's built-in TextToSpeech through MainActivity's `flowly/voice`.
class TtsVoiceGuide implements VoiceGuide {
  static const _channel = MethodChannel('flowly/voice');

  @override
  Future<void> announce(RunnerStep step) async {
    try {
      await _channel.invokeMethod('speak', {'text': announcementFor(step)});
    } catch (_) {
      // No TTS engine on this device: guidance is optional, keep running.
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }
}

/// What gets spoken for [step], e.g. "Stretch, 5 minutes".
String announcementFor(RunnerStep step) {
  final secs = step.durationSecs;
  final length = secs >= 60 && secs % 60 == 0
      ? '${secs ~/ 60} minute${secs == 60 ? '' : 's'}'
      : secs >= 60
      ? '${secs ~/ 60} minutes ${secs % 60} seconds'
      : '$secs second${secs == 1 ? '' : 's'}';
  return '${step.isBreak ? 'Break' : step.title}, $length';
}
