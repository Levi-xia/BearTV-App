import 'models.dart';

double computeRoomTargetPosition(
  WatchRoomPlayback playback,
  int clientNowMs, {
  int clockOffsetMs = 0,
}) {
  if (!playback.playing) return playback.positionSeconds;
  final elapsedMs =
      (clientNowMs + clockOffsetMs - playback.effectiveAt).clamp(0, 86400000);
  return playback.positionSeconds + elapsedMs * playback.playbackRate / 1000;
}

bool isRoomHostStalled({
  required bool paused,
  required int lastAdvanceAt,
  required int now,
  int thresholdMs = 1500,
}) =>
    !paused && lastAdvanceAt > 0 && now - lastAdvanceAt > thresholdMs;

bool shouldSeekRoom({
  required double driftSeconds,
  required int now,
  required int lastSeekAt,
  required bool ready,
  required bool paused,
  bool force = false,
}) {
  if (!ready) return false;
  if (force) return true;
  if (paused && driftSeconds.abs() > .25) return true;
  return driftSeconds.abs() > 1.5 && now - lastSeekAt > 3500;
}

bool shouldReanchorRoom({
  required double driftSeconds,
  required int effectiveAt,
  required int now,
  required bool stalled,
  int clockOffsetMs = 0,
  bool force = false,
}) {
  if (force || stalled) return false;
  return driftSeconds.abs() > 1 && now + clockOffsetMs - effectiveAt > 4000;
}

double correctedRoomPlaybackRate({
  required WatchRoomPlayback playback,
  required double driftSeconds,
}) {
  if (!playback.playing || driftSeconds.abs() <= .25) {
    return playback.playbackRate;
  }
  return (playback.playbackRate + (driftSeconds > 0 ? .04 : -.04))
      .clamp(.25, 4)
      .toDouble();
}
