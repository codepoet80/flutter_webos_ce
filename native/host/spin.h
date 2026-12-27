// The animation of a turn, shared by the programs and the launcher.
#pragma once

#define SPIN_SECONDS 0.3

// How far short of turn [to] the picture still is, in degrees counterclockwise,
// [t] of the way through easing from turn [from]; the short way round.
static inline double spin_degrees(int from, int to, double t) {
  if (t >= 1) return 0;
  if (t < 0) t = 0;
  int quarters = (from - to + 6) % 4 - 2;
  return quarters * 90 * (1 - t * t * (3 - 2 * t));
}
