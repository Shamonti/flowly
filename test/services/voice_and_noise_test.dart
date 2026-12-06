import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flowly/features/runner/runner_models.dart';
import 'package:flowly/services/noise_player.dart';
import 'package:flowly/services/voice_guide.dart';
import 'package:flutter/services.dart' show rootBundle;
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

  test('the rain loop is bundled where AssetSource looks for it', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // AssetSource prefixes "assets/"; a wrong path would fail silently.
    final bytes = await rootBundle.load('assets/$kRainAsset');
    expect(bytes.lengthInBytes, greaterThan(10000));
    expect(String.fromCharCodes(bytes.buffer.asUint8List(0, 4)), 'OggS');
  });

  test('rain player applies a quick burst in order, loading once', () async {
    final fake = _FakePlayer();
    final noise = NoisePlayer(create: () => fake);
    unawaited(noise.setPlaying(true));
    unawaited(noise.setPlaying(false));
    unawaited(noise.setPlaying(true));
    await noise.setPlaying(false);
    expect(fake.calls, [
      'loop',
      'volume',
      'play:$kRainAsset',
      'pause',
      'resume',
      'pause',
    ]);

    await noise.stop();
    expect(fake.calls.sublist(6), ['stop', 'dispose']);
  });
}

class _FakePlayer extends Fake implements AudioPlayer {
  final calls = <String>[];

  @override
  Future<void> setReleaseMode(ReleaseMode releaseMode) async =>
      calls.add('loop');

  @override
  Future<void> setVolume(double volume) async => calls.add('volume');

  @override
  Future<void> play(
    Source source, {
    double? volume,
    double? balance,
    AudioContext? ctx,
    Duration? position,
    PlayerMode? mode,
  }) async => calls.add('play:${(source as AssetSource).path}');

  @override
  Future<void> resume() async => calls.add('resume');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> dispose() async => calls.add('dispose');
}
