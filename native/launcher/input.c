#include <stdint.h>
#include "launcher.h"
#include "sdl.h"

int input_poll(int video) {
  SDL_Event e;
  while (SDL_PollEvent(&e)) {
    if (e.type == 12 /* SDL_QUIT */) return 1;
    if (e.type == 1 /* SDL_ACTIVEEVENT */ && e.active.state & 4 /* SDL_APPACTIVE */ && video >= 0) {
      uint32_t message[3] = {23 /* in front or not */, e.active.gain, 0};
      io_all(video, message, sizeof message, 1);
      say("launcher: %s", e.active.gain ? "in front" : "out of sight");
    }
    if (e.type == 2 /* SDL_KEYDOWN */ && video >= 0) {
      uint32_t message[5] = {21 /* LPDK_KEY */, 1, 8, e.key.keysym.sym, e.key.keysym.unicode};
      io_all(video, message, sizeof message, 1);
    }
    int action = e.type == 5 ? 0 : e.type == 4 ? 1 : e.type == 6 ? 2 : -1;
    if (action < 0 || video < 0 || (action == 1 && !e.motion.state)) continue;
    int x = action == 1 ? e.motion.x : e.button.x, y = action == 1 ? e.motion.y : e.button.y;
    uint32_t message[6] = {20 /* LPDK_TOUCH */, e.button.which, 12, action, x, y};
    io_all(video, message, sizeof message, 1);
  }
  return 0;
}
