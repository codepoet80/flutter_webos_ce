// Drawing with the GPU: the engine's OpenGL ES calls are streamed to the launcher.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <unistd.h>
#include "host.h"
#include "layout.h"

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

static FlutterTransformation turned(void *data) {
  double m[6];
  turn_matrix(turn, width, height, m);
  return (FlutterTransformation){m[0], m[1], m[2], m[3], m[4], m[5], 0, 0, 1};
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
  renderer->open_gl.surface_transformation = turned;
  renderer->open_gl.fbo_callback = framebuffer;
  renderer->open_gl.gl_proc_resolver = resolve;
  return 0;
}
