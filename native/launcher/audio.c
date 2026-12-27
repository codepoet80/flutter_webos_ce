// Plays what the app mixes: asks it for a period whenever there is room.
#include <unistd.h>
#include "launcher.h"
#include "ring.h"
#include "sdl.h"

#define PERIOD_BYTES 4096  // 1024 frames of 16-bit stereo.

static ring_t ring;
static int sound = -1, asked, playing;

static void fill(void *data, uint8_t *stream, int length) { ring_read(&ring, stream, length); }

void audio_stop(void) {
  if (sound < 0) return;
  SDL_CloseAudio();
  close(sound);
  sound = -1;
}

void audio_start(int socket) {
  audio_stop();
  SDL_AudioSpec want = {.freq = 44100, .format = 0x8010 /* signed 16-bit */, .channels = 2, .samples = 1024,
                        .callback = fill};
  if (SDL_OpenAudio(&want, 0)) {
    say("launcher: sound failed to open: %s", SDL_GetError());
    close(socket);
    return;
  }
  ring.written = ring.read = 0;
  sound = socket, asked = playing = 0;  // Plays once there is enough for a burst.
  say("launcher: sound opened");
}

int audio_socket(void) { return sound; }

void audio_ask(void) {
  if (sound < 0 || asked || ring_room(&ring) < PERIOD_BYTES) return;
  if (write(sound, "+", 1) == 1) asked = 1;
  else audio_stop();
}

void audio_receive(void) {
  static uint8_t period[PERIOD_BYTES];
  if (!asked || io_all(sound, period, sizeof period, 0)) {
    audio_stop();  // The app closed its end.
    return;
  }
  ring_write(&ring, period, sizeof period);
  asked = 0;
  if (!playing && ring_room(&ring) < PERIOD_BYTES) playing = 1, SDL_PauseAudio(0);
}
