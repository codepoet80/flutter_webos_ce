#include <GLES2/gl2.h>
#include <stdio.h>
#include <stdlib.h>
#include "../host/turned_quad.h"
#include "font.h"
#include "launcher.h"
#include "sdl.h"

int width, height;

int screen_open(void) {
  if (SDL_Init(0x20 /* video */ | 0x200 /* joystick */)) return say("launcher: SDL failed: %s", SDL_GetError()), -1;
  SDL_EnableUNICODE(1);  // So that key presses say which character they type.
  SDL_GL_SetAttribute(17 /* Palm's SDL_GL_CONTEXT_MAJOR_VERSION */, 2);
  const char *w = getenv("LUNACY_PDK_SCREEN_W"), *h = getenv("LUNACY_PDK_SCREEN_H");
  SDL_Surface *screen = SDL_SetVideoMode(w ? atoi(w) : 0, h ? atoi(h) : 0, 0, 2 /* SDL_OPENGL */);
  if (!screen) screen = SDL_SetVideoMode(1024, 768, 0, 2);
  if (!screen) return say("launcher: no video: %s", SDL_GetError()), -1;
  width = screen->w, height = screen->h;
  const char *renderer = (const char *)glGetString(GL_RENDERER);
  say("launcher: screen %dx%d, drawn by %s", width, height, renderer ? renderer : "?");
  return 0;
}

static void box(int x, int y, int w, int h, float r, float g, float b) {
  glScissor(x, height - y - h, w, h), glClearColor(r, g, b, 1), glClear(GL_COLOR_BUFFER_BIT);
}
static void text(int x, int y, int scale, const char *s, float r, float g, float b) {
  for (; *s; s++, x += 6 * scale) {
    const uint8_t *glyph = font_glyph(*s);
    for (int column = 0; glyph && column < 5; column++)
      for (int row = 0; row < 7; row++)
        if (glyph[column] >> row & 1) box(x + column * scale, y + row * scale, scale, scale, r, g, b);
  }
}
// The software-drawn program's picture, as one textured rectangle.
static GLuint quad_program, quad_texture;
void screen_show_picture(const uint8_t *pixels, int turn, double degrees) {
  if (!quad_program) {
    const char *vs = TURNED_VERTEX_SHADER;
    const char *fs = "precision mediump float; varying vec2 t; uniform sampler2D s; void main() { gl_FragColor = vec4(texture2D(s, t).rgb, 1.0); }";
    GLuint v = glCreateShader(GL_VERTEX_SHADER), f = glCreateShader(GL_FRAGMENT_SHADER);
    glShaderSource(v, 1, &vs, NULL), glShaderSource(f, 1, &fs, NULL), glCompileShader(v), glCompileShader(f);
    quad_program = glCreateProgram(), glAttachShader(quad_program, v), glAttachShader(quad_program, f);
    glBindAttribLocation(quad_program, 0, "p"), glBindAttribLocation(quad_program, 1, "q"), glLinkProgram(quad_program);
    glGenTextures(1, &quad_texture);
  }
  // The picture's first row is its top.
  float from[8];
  for (int i = 0; i < 8; i++) from[i] = i & 1 ? 1 - picture_corners[turn & 3][i] : picture_corners[turn & 3][i];
  glBindFramebuffer(GL_FRAMEBUFFER, 0), glViewport(0, 0, width, height), glDisable(GL_SCISSOR_TEST), glDisable(GL_BLEND);
  glDisable(GL_DEPTH_TEST), glDisable(GL_CULL_FACE), glDisable(GL_STENCIL_TEST), glColorMask(1, 1, 1, 1);
  glActiveTexture(GL_TEXTURE0), glBindTexture(GL_TEXTURE_2D, quad_texture);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST), glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE), glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, turn & 1 ? height : width, turn & 1 ? width : height, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
  glBindBuffer(GL_ARRAY_BUFFER, 0), glUseProgram(quad_program);
  glUniform2f(glGetUniformLocation(quad_program, "size"), width, height);
  glUniform1f(glGetUniformLocation(quad_program, "angle"), degrees * 3.14159265f / 180);
  glClearColor(0, 0, 0, 1), glClear(GL_COLOR_BUFFER_BIT);
  glVertexAttribPointer(0, 2, GL_FLOAT, 0, 0, screen_corners), glEnableVertexAttribArray(0);
  glVertexAttribPointer(1, 2, GL_FLOAT, 0, 0, from), glEnableVertexAttribArray(1);
  glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
  SDL_GL_SwapBuffers();
}


void screen_failed(void) {
  glBindFramebuffer(GL_FRAMEBUFFER, 0), glColorMask(1, 1, 1, 1), glViewport(0, 0, width, height);
  glDisable(GL_SCISSOR_TEST), glClearColor(0, 0, 0.15f, 1), glClear(GL_COLOR_BUFFER_BIT);
  glEnable(GL_SCISSOR_TEST);
  const int s = width >= 800 ? 4 : 2;
  text(20, 20, s, "THIS APP COULD NOT START", 1, 1, 1);
  char shown[sizeof log_path];
  int i = 0;
  // The font has capitals only.
  for (; log_path[i]; i++) shown[i] = log_path[i] >= 'a' && log_path[i] <= 'z' ? log_path[i] - 32 : log_path[i];
  shown[i] = 0;
  text(20, 20 + 12 * s, width >= 800 ? 2 : 1, shown, 1, 1, 0.5f);
  glDisable(GL_SCISSOR_TEST);
  SDL_GL_SwapBuffers();
}
