import 'package:bear_tv_mobile/player/player_lock_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unlocked lock button follows the controls', () {
    expect(
      shouldShowPlayerLockButton(
        locked: false,
        controlsVisible: true,
        lockUiVisible: false,
      ),
      isTrue,
    );
    expect(
      shouldShowPlayerLockButton(
        locked: false,
        controlsVisible: false,
        lockUiVisible: false,
      ),
      isFalse,
    );
  });

  test('locked UI shows only after the locked screen is tapped', () {
    expect(
      shouldShowPlayerLockButton(
        locked: true,
        controlsVisible: false,
        lockUiVisible: false,
      ),
      isFalse,
    );
    expect(
      shouldShowPlayerLockButton(
        locked: true,
        controlsVisible: false,
        lockUiVisible: true,
      ),
      isTrue,
    );
  });

  test('read-only progress exists only while the locked UI is visible', () {
    expect(
      shouldShowPlayerLockedProgress(
        locked: true,
        lockUiVisible: true,
      ),
      isTrue,
    );
    expect(
      shouldShowPlayerLockedProgress(
        locked: true,
        lockUiVisible: false,
      ),
      isFalse,
    );
    expect(
      shouldShowPlayerLockedProgress(
        locked: false,
        lockUiVisible: true,
      ),
      isFalse,
    );
  });
}
