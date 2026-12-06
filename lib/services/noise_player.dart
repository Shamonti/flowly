import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bundled rain loop (see README for its source and licence).
const kRainAsset = 'audio/rain.ogg';

final noisePlayerProvider = Provider<NoisePlayer>((ref) {
  final player = NoisePlayer();
  ref.onDispose(player.stop);
  return player;
});

/// Loops rain sounds during a run. One instance for the whole app, driven
/// by [setPlaying]: commands run one after another, so a quick
/// pause/resume/stop burst always ends in the last state asked for.
class NoisePlayer {
  NoisePlayer({AudioPlayer Function()? create})
    : _create = create ?? AudioPlayer.new;

  final AudioPlayer Function() _create;
  AudioPlayer? _player;
  var _sourceSet = false;
  Future<void> _queue = Future.value();

  Future<void> setPlaying(bool playing) =>
      _run(() => playing ? _play() : _player?.pause());

  /// Releases the player; the next [setPlaying] (true) builds a fresh one.
  Future<void> stop() => _run(() async {
    final player = _player;
    _player = null;
    _sourceSet = false;
    await player?.stop();
    await player?.dispose();
  });

  Future<void> _play() async {
    final player = _player ??= _create();
    if (_sourceSet) return player.resume();
    await player.setReleaseMode(ReleaseMode.loop);
    await player.setVolume(0.35);
    await player.play(AssetSource(kRainAsset));
    _sourceSet = true;
  }

  Future<void> _run(Future<void>? Function() command) =>
      _queue = _queue.then((_) async {
        try {
          await command();
        } catch (_) {
          // Audio unavailable (no output device, tests): rain is optional.
        }
      });
}
