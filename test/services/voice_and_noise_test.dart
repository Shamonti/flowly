import 'dart:typed_data';

import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/services/noise_player.dart';
import 'package:flowly/services/voice_guide.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('announcementFor speaks title and length', () {
    RunnerStep step(int secs, {bool isBreak = false}) => RunnerStep(
      stepId: 's',
      title: 'Stretch',
      durationSecs: secs,
      isBreak: isBreak,
    );
    expect(announcementFor(step(300)), 'Stretch, 5 minutes');
    expect(announcementFor(step(60)), 'Stretch, 1 minute');
    expect(announcementFor(step(90)), 'Stretch, 1 minutes 30 seconds');
    expect(announcementFor(step(1)), 'Stretch, 1 second');
    expect(announcementFor(step(45, isBreak: true)), 'Break, 45 seconds');
    expect(timeUpAnnouncementFor(step(300)), "Stretch, time's up");
    expect(timeUpAnnouncementFor(step(45, isBreak: true)), "Break, time's up");
  });

  test('brownNoiseWav writes a valid mono 16-bit PCM WAV', () {
    final wav = brownNoiseWav(seconds: 1, sampleRate: 8000);
    final data = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(data.getUint16(22, Endian.little), 1);
    expect(data.getUint32(24, Endian.little), 8000);
    expect(data.getUint16(34, Endian.little), 16);
    expect(data.getUint32(40, Endian.little), 16000);
    expect(wav.length, 44 + 16000);
    expect(data.getUint32(4, Endian.little), wav.length - 8);
  });
}
