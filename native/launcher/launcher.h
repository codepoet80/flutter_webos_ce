// The launcher: an ordinary soft-float PDK app that runs the hard-float Flutter program as its
// child, and draws and listens for touches for it.
#pragma once
#include <stddef.h>
#include <stdint.h>

extern int width, height, lunacy, dpi;
extern char app_id[128], log_path[256];

// log.c
double now(void);
void say(const char *format, ...);
int io_all(int fd, void *bytes, size_t n, int writing);

// screen.c
extern char media[];  // Where the user's files are.

void keyboard(int on);
void bus_begin(void);  // bus_start with the device's library.

// Sound: [socket] asks the app for it, and SDL plays it.
void audio_start(int socket);
void audio_stop(void);
int audio_socket(void);
void audio_ask(void);
void audio_receive(void);
int screen_open(void);
void screen_show_picture(const uint8_t *rgbx, int turn, double degrees);
void screen_failed(void);

// input.c: passes touches to `video`, when it is open. Returns 1 when the card is closed.
int input_poll(int video);

// programs.c
enum { CLOSED = -1, FAILED = 0, QUIT = 1 };
// Runs one Flutter program until it ends or the card is closed. `state` is a file that stays
// while a program that draws with the GPU is not yet known to be safe, or NULL.
int program_run(int server, const char *program, int software, const char *state);

// replay.c
const uint8_t *replay_batch(const uint8_t *batch, size_t len, size_t *out_len);
int replay_frames(void);
