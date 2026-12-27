// How the interface lies on the screen. A turn counts quarter turns,
// counterclockwise, of what the app draws against the screen.
#pragma once

// Screen pixels to a logical one: by the screen's density, at least one to one,
// and never so dense that fewer than 360 logical pixels fit across.
double pixel_ratio(int width, int height, int dpi);

// The turn that shows the [index]th orientation (portraitUp, landscapeLeft,
// portraitDown, landscapeRight) on a screen that is [wide] or tall.
int turn_for_orientation(int index, int wide);

// The turn to draw with: [held], if [allowed] (bits by orientation, 0 is any),
// else the [current] one if that is, else the first that is.
int turn_to_use(unsigned allowed, int held, int current, int wide);

// Where on the turned picture a point of a [width] by [height] screen is.
void turn_point(int turn, int width, int height, double x, double y, double *to_x, double *to_y);

// The way back: scaleX, skewX, transX, skewY, scaleY, transY from the picture to
// the screen.
void turn_matrix(int turn, int width, int height, double m[6]);
