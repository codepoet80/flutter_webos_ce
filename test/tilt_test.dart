import 'package:test/test.dart';

import 'c_program.dart';

void main() {
  test('the accelerometer says which way the screen is held', () async {
    final out = await runC(
      r'''
#include <stdio.h>
#include "tilt.h"
int main(void) {
  // A tall screen: axis 0 is rightward, axis 1 is downward.
  printf("%d", tilt_turn(0, 32768, 0, 0, 2));       // Upright.
  printf("%d", tilt_turn(32768, 0, 0, 0, 0));       // Right edge down.
  printf("%d", tilt_turn(0, -32768, 0, 0, 0));      // Upside down.
  printf("%d", tilt_turn(-32768, 0, 0, 0, 0));      // Left edge down.
  printf("%d", tilt_turn(3000, 3000, 32000, 0, 3)); // Flat: as it was.
  printf(" ");
  // A wide one, as the TouchPad: axis 0 is upward, axis 1 is rightward.
  printf("%d", tilt_turn(-32768, 0, 0, 1, 2));
  printf("%d", tilt_turn(0, 32768, 0, 1, 0));
  return 0;
}
''',
      ['native/launcher/tilt_turn.c'],
      'native/launcher',
    );
    expect(out, '01233 01');
  });
}
