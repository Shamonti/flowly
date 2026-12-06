import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

/// Loops soft brown noise during a run. The sound is generated on the
/// device the first time, so no audio file ships with the app.
class NoisePlayer {
  AudioPlayer? _player;

  Future<void> start() async {
    try {
      final player = _player ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(0.35);
      await player.play(DeviceFileSource((await _noiseFile()).path));
    } catch (_) {
      // Audio unavailable (no output device, tests): noise is optional.
    }
  }

  Future<void> pause() async {
    try {
      await _player?.pause();
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _player?.stop();
      await _player?.dispose();
    } catch (_) {}
    _player = null;
  }

  static Future<File> _noiseFile() async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/brown_noise_v1.wav');
    if (!await file.exists()) await file.writeAsBytes(brownNoiseWav());
    return file;
  }
}

/// 16-bit mono PCM WAV of brown noise (a leaky random walk), [seconds] long.
Uint8List brownNoiseWav({int seconds = 10, int sampleRate = 22050}) {
  final samples = seconds * sampleRate;
  final data = ByteData(44 + samples * 2);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + samples * 2, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  data.setUint32(16, 16, Endian.little); // PCM chunk size
  data.setUint16(20, 1, Endian.little); // PCM
  data.setUint16(22, 1, Endian.little); // mono
  data.setUint32(24, sampleRate, Endian.little);
  data.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  data.setUint16(32, 2, Endian.little); // block align
  data.setUint16(34, 16, Endian.little); // bits per sample
  ascii(36, 'data');
  data.setUint32(40, samples * 2, Endian.little);

  final random = Random(7);
  var level = 0.0;
  for (var i = 0; i < samples; i++) {
    level = (level * 0.995 + (random.nextDouble() * 2 - 1) * 0.08).clamp(
      -1.0,
      1.0,
    );
    data.setInt16(44 + i * 2, (level * 20000).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}
