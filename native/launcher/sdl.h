// SDL 1.2's ABI, only what is used: the device has the library.
#pragma once
#include <stdint.h>
typedef struct { uint32_t flags; void *format; int w, h; } SDL_Surface;
typedef union {
  uint8_t type;
  struct { uint8_t type, gain, state; } active;
  struct { uint8_t type, which, button, state; uint16_t x, y; } button;
  struct { uint8_t type, which, state; uint16_t x, y; } motion;
  struct {
    uint8_t type, which, state;
    struct { uint8_t scancode; int sym, mod; uint16_t unicode; } keysym;
  } key;
  uint8_t room[128];
} SDL_Event;
typedef struct {
  int freq;
  uint16_t format;
  uint8_t channels, silence;
  uint16_t samples, padding;
  uint32_t size;
  void (*callback)(void *, uint8_t *, int);
  void *userdata;
} SDL_AudioSpec;
int SDL_OpenAudio(SDL_AudioSpec *, SDL_AudioSpec *);
void SDL_PauseAudio(int);
void SDL_CloseAudio(void);
int SDL_Init(uint32_t);
typedef struct _SDL_Joystick SDL_Joystick;
int SDL_NumJoysticks(void);
SDL_Joystick *SDL_JoystickOpen(int);
void SDL_JoystickUpdate(void);
int16_t SDL_JoystickGetAxis(SDL_Joystick *, int);
SDL_Surface *SDL_SetVideoMode(int, int, int, uint32_t);
int SDL_GL_SetAttribute(int, int);
void SDL_GL_SwapBuffers(void);
int SDL_PollEvent(SDL_Event *);
char *SDL_GetError(void);
int SDL_EnableUNICODE(int);
