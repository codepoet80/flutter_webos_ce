#include <stdlib.h>
#include "tilt.h"

int tilt_turn(int a0, int a1, int a2, int wide, int previous) {
  // Which way gravity pulls on the screen.
  int right = wide ? a1 : a0, up = wide ? a0 : -a1;
  const int enough = 32768 * 6 / 10;
  if (abs(right) > enough && abs(right) > abs(up)) return right > 0 ? 1 : 3;
  if (abs(up) > enough && abs(up) > abs(right)) return up > 0 ? 2 : 0;
  (void)a2;
  return previous;
}
