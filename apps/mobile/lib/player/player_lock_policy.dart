bool shouldShowPlayerLockButton({
  required bool locked,
  required bool controlsVisible,
  required bool lockUiVisible,
}) =>
    locked ? lockUiVisible : controlsVisible;

bool shouldShowPlayerLockedProgress({
  required bool locked,
  required bool lockUiVisible,
}) =>
    locked && lockUiVisible;
