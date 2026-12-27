// Drawing with the GPU: the engine's OpenGL ES calls are streamed to the launcher.
#define _GNU_SOURCE
#include <GLES2/gl2.h>
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdlib.h>
#include <unistd.h>
#include "host.h"
#include "turned_quad.h"

void lunacy_gl_mode(int w, int h);
int lunacy_gl_swap(void);

// Lunacy's GL client asks for its connection under this name.
int LUNACY_Connect(const char *hello) { return connect_launcher(hello); }

// Sends one message on one of its connections; the engine's threads take turns.
static int write_whole(int fd, const void *bytes, size_t n) {
  const char *from = bytes;
  for (size_t done = 0; done < n;) {
    ssize_t sent = write(fd, from + done, n - done);
    if (sent >= 0) done += (size_t)sent;
    else if (errno != EINTR) return -1;
  }
  return 0;
}

int LUNACY_Send(int fd, uint32_t type, uint32_t a, const void *bytes, uint32_t length) {
  static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
  uint32_t header[3] = {type, a, length};
  if (fd < 0) return -1;
  pthread_mutex_lock(&lock);
  int failed = write_whole(fd, header, sizeof header) || (length && write_whole(fd, bytes, length));
  pthread_mutex_unlock(&lock);
  return failed ? -1 : 0;
}

static bool make_current(void *data) { return true; }
static bool clear_current(void *data) { return true; }
static uint32_t framebuffer(void *data) { return 0; }
static void *resolve(void *data, const char *name) { return dlsym(RTLD_DEFAULT, name); }
static bool present(void *data) {
  lunacy_gl_swap();
  return true;
}

// The engine draws each frame offscreen, and it is turned onto the screen here.
// (A transformation on the engine's own surface will not do: the engine sizes the
// surface to the transformed picture, which is wrong part way through a turn.)
typedef struct {
  GLuint texture, framebuffer;
} Store;

static void keep(void *data) {}

static bool create_store(const FlutterBackingStoreConfig *config, FlutterBackingStore *store, void *data) {
  Store *made = malloc(sizeof *made);
  if (!made) return false;
  glGenTextures(1, &made->texture);
  glBindTexture(GL_TEXTURE_2D, made->texture);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
  glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, config->size.width, config->size.height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
  glGenFramebuffers(1, &made->framebuffer);
  glBindFramebuffer(GL_FRAMEBUFFER, made->framebuffer);
  glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, made->texture, 0);
  store->type = kFlutterBackingStoreTypeOpenGL;
  store->user_data = made;
  store->open_gl.type = kFlutterOpenGLTargetTypeFramebuffer;
  store->open_gl.framebuffer.target = 0x8058 /* GL_RGBA8_OES */;
  store->open_gl.framebuffer.name = made->framebuffer;
  store->open_gl.framebuffer.destruction_callback = keep;  // collect_store does it.
  return true;
}

static bool collect_store(const FlutterBackingStore *store, void *data) {
  Store *made = store->user_data;
  glDeleteFramebuffers(1, &made->framebuffer);
  glDeleteTextures(1, &made->texture);
  free(made);
  return true;
}

static bool present_layers(const FlutterLayer **layers, size_t count, void *data) {
  static GLuint program;
  static GLint size, angle;
  if (!program) {
    const char *vs = TURNED_VERTEX_SHADER;
    const char *fs = "precision mediump float; varying vec2 t; uniform sampler2D s; void main() { gl_FragColor = texture2D(s, t); }";
    GLuint v = glCreateShader(GL_VERTEX_SHADER), f = glCreateShader(GL_FRAGMENT_SHADER);
    glShaderSource(v, 1, &vs, NULL), glShaderSource(f, 1, &fs, NULL), glCompileShader(v), glCompileShader(f);
    program = glCreateProgram(), glAttachShader(program, v), glAttachShader(program, f);
    glBindAttribLocation(program, 0, "p"), glBindAttribLocation(program, 1, "q"), glLinkProgram(program);
    size = glGetUniformLocation(program, "size"), angle = glGetUniformLocation(program, "angle");
  }
  glBindFramebuffer(GL_FRAMEBUFFER, 0), glViewport(0, 0, width, height);
  glDisable(GL_SCISSOR_TEST), glDisable(GL_DEPTH_TEST), glDisable(GL_STENCIL_TEST), glDisable(GL_CULL_FACE);
  glColorMask(1, 1, 1, 1), glClearColor(0, 0, 0, 1), glClear(GL_COLOR_BUFFER_BIT);
  glUseProgram(program), glUniform2f(size, width, height), glUniform1f(angle, short_of_turn * 3.14159265 / 180);
  glActiveTexture(GL_TEXTURE0), glBindBuffer(GL_ARRAY_BUFFER, 0);
  glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, screen_corners), glEnableVertexAttribArray(0);
  glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 0, picture_corners[turn]), glEnableVertexAttribArray(1);
  // Layers over the first are the engine's overlays, which let it show through.
  for (size_t i = 0; i < count; i++) {
    if (layers[i]->type != kFlutterLayerContentTypeBackingStore) continue;
    const Store *made = layers[i]->backing_store->user_data;
    if (i) glEnable(GL_BLEND), glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    else glDisable(GL_BLEND);
    glBindTexture(GL_TEXTURE_2D, made->texture);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
  }
  glDisableVertexAttribArray(1), glDisableVertexAttribArray(0);
  lunacy_gl_swap();
  return true;
}

void renderer_compositor(FlutterCompositor *compositor) {
  compositor->struct_size = sizeof *compositor;
  compositor->create_backing_store_callback = create_store;
  compositor->collect_backing_store_callback = collect_store;
  compositor->present_layers_callback = present_layers;
}

int renderer_start(FlutterRendererConfig *renderer) {
  int32_t mode[3] = {width, height, 0};
  send_message(1 /* LPDK_VIDEO_MODE */, 1 /* OpenGL ES */, mode, sizeof mode);
  lunacy_gl_mode(width, height);
  renderer->type = kOpenGL;
  renderer->open_gl.struct_size = sizeof renderer->open_gl;
  renderer->open_gl.make_current = make_current;
  renderer->open_gl.clear_current = clear_current;
  renderer->open_gl.present = present;
  renderer->open_gl.fbo_callback = framebuffer;
  renderer->open_gl.gl_proc_resolver = resolve;
  return 0;
}
