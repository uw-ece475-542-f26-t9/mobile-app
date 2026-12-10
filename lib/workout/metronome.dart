import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

/// Which half of the rep a metronome tick marks.
enum Beat { up, down }

/// Plays the set's sounds: the metronome ticks and the stop alarm.
abstract class TickPlayer {
  /// Gets the sounds ready ahead of the first tick.
  void preload() {}
  Future<void> play(Beat beat);

  /// The alarm for the model's stop warning.
  Future<void> playStopAlarm();
  Future<void> dispose();
}

/// The bundled sounds in assets/sounds/: a high tick for up, a low tick for
/// down, and a two-tone alarm for stop.
class AudioTickPlayer implements TickPlayer {
  static const _stopAlarm = 'stop_alarm';

  final _players = <String, Future<AudioPlayer>>{};

  Future<AudioPlayer> _load(String sound) =>
      _players[sound] ??= _create(sound)..ignore(); // errors surface in _play()

  Future<AudioPlayer> _create(String sound) async {
    final player = AudioPlayer(playerId: 'set-$sound');
    await player.setReleaseMode(ReleaseMode.stop);
    try {
      await player.setPlayerMode(PlayerMode.lowLatency);
    } catch (_) {
      // Not every platform has a low-latency mode; the default works too.
    }
    await player.setSource(AssetSource('sounds/$sound.wav'));
    return player;
  }

  /// Loads both sounds so the first ticks aren't late.
  @override
  void preload() {
    for (final beat in Beat.values) {
      _load('tick_${beat.name}');
    }
    _load(_stopAlarm);
  }

  @override
  Future<void> play(Beat beat) => _play('tick_${beat.name}');

  @override
  Future<void> playStopAlarm() => _play(_stopAlarm);

  Future<void> _play(String sound) async {
    try {
      final player = await _load(sound);
      await player.stop();
      await player.resume();
    } catch (e) {
      // A missed sound shouldn't break the set; the screen still shows it.
      debugPrint('Playing $sound failed: $e');
      _players.remove(sound);
    }
  }

  @override
  Future<void> dispose() async {
    for (final player in _players.values) {
      try {
        await (await player).dispose();
      } catch (_) {}
    }
    _players.clear();
  }
}

/// A 60 bpm metronome for the set's tempo: the up beat (lift) and the down
/// beat (lowering) alternate, one per second, so a rep takes two seconds.
class Metronome {
  Metronome({TickPlayer? player, this.bpm = 60})
    : _player = player ?? AudioTickPlayer();

  final int bpm;
  final TickPlayer _player;
  Timer? _timer;
  int _ticks = 0;

  /// The beat that just ticked, or null while the metronome is off. The
  /// workout screen shows it beside the sound.
  final ValueNotifier<Beat?> beat = ValueNotifier(null);

  bool get running => _timer != null;

  /// Loads the tick sounds now, so the set's first tick is on time.
  void preload() => _player.preload();

  Duration get period => Duration(microseconds: 60000000 ~/ bpm);

  /// Starts on the up beat.
  void start() {
    if (running) return;
    _ticks = 0;
    _tick();
    _timer = Timer.periodic(period, (_) => _tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    beat.value = null;
  }

  /// The model's stop warning: the ticks stop and the alarm plays.
  void stopWithAlarm() {
    stop();
    unawaited(_player.playStopAlarm());
  }

  void _tick() {
    final now = _ticks.isEven ? Beat.up : Beat.down;
    _ticks++;
    beat.value = now;
    unawaited(_player.play(now));
  }

  void dispose() {
    stop();
    beat.dispose();
    unawaited(_player.dispose());
  }
}
