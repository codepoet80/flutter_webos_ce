// How the device is held, from webOS's accelerometer (SDL joystick 0).
#pragma once

// The turn (quarter turns counterclockwise against the screen) that stands what
// is drawn upright, given the three axes, 32768 to 1 g; [previous] while the
// device is too flat or between two to say. On a [wide] screen, as a TouchPad's,
// axis 0 is toward the top and axis 1 toward the right; on a tall one, axis 0 is
// toward the right and axis 1 toward the bottom.
int tilt_turn(int a0, int a1, int a2, int wide, int previous);

// Looks at the accelerometer. Returns the turn, or -1 with none to ask.
int tilt_read(int wide);

// webOS's rotation lock, from a reply to getPreferences: 1 locked, 0 not, -1 when the reply does
// not say. The preference holds the orientation locked to, and 0 is no orientation.
int rotation_lock(const char *reply);
