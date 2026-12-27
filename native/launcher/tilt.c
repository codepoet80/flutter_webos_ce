#include <stddef.h>
#include "sdl.h"
#include "tilt.h"

int tilt_read(int wide) {
  static SDL_Joystick *accelerometer;
  static int tried, turn;
  if (!tried) {
    tried = 1;
    if (SDL_NumJoysticks() > 0) accelerometer = SDL_JoystickOpen(0);
  }
  if (!accelerometer) return -1;
  SDL_JoystickUpdate();
  int a0 = SDL_JoystickGetAxis(accelerometer, 0), a1 = SDL_JoystickGetAxis(accelerometer, 1),
      a2 = SDL_JoystickGetAxis(accelerometer, 2);
  // Nothing at all is what an accelerometer that has not reported yet gives.
  if (!a0 && !a1 && !a2) return -1;
  return turn = tilt_turn(a0, a1, a2, wide, turn);
}
