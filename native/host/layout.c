#include "layout.h"

double pixel_ratio(int width, int height, int dpi) {
  int across = width < height ? width : height;
  double most = across / 360.0;
  if (across <= 480) return most;
  double ratio = dpi / 160.0;
  if (ratio > most) ratio = most;
  return ratio > 1 ? ratio : 1;
}

int turn_for_orientation(int index, int wide) { return ((wide ? 1 : 0) - index + 4) % 4; }

static int permits(unsigned allowed, int turn, int wide) {
  for (int i = 0; i < 4; i++)
    if (turn_for_orientation(i, wide) == turn) return !allowed || (allowed >> i & 1);
  return 0;
}

int turn_to_use(unsigned allowed, int held, int current, int wide, int keyboard) {
  if (keyboard) held = 0;
  if (permits(allowed, held, wide)) return held;
  if (permits(allowed, current, wide)) return current;
  static const int order[] = {0, 1, 3, 2};  // Upright, either side, upside down.
  for (int i = 0; i < 4; i++)
    if (allowed >> order[i] & 1) return turn_for_orientation(order[i], wide);
  return current;
}

void turn_point(int turn, int width, int height, double x, double y, double *to_x, double *to_y) {
  *to_x = turn == 1 ? height - y : turn == 2 ? width - x : turn == 3 ? y : x;
  *to_y = turn == 1 ? x : turn == 2 ? height - y : turn == 3 ? width - x : y;
}
