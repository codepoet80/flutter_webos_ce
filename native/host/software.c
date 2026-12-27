// Drawing without the GPU: pictures go to the launcher through a mapped file.
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <unistd.h>
#include "host.h"

static uint32_t *pixels;

static bool present(void *data, const void *from, size_t row_bytes, size_t rows) {
  // The picture is as the app sees it; the launcher turns it onto the screen.
  size_t across = turn & 1 ? height : width, down = turn & 1 ? width : height;
  size_t w = row_bytes / 4 < across ? row_bytes / 4 : across;
  for (size_t y = 0; y < rows && y < down; y++) {
    const uint32_t *source = (const uint32_t *)((const char *)from + y * row_bytes);
    uint32_t *to = pixels + y * across;
    for (size_t x = 0; x < w; x++) {  // Skia's BGRA to RGBX.
      uint32_t p = source[x];
      to[x] = 0xff000000 | (p & 0x0000ff00) | ((p >> 16) & 0xff) | ((p & 0xff) << 16);
    }
  }
  send_message(2 /* LPDK_FRAME */, 0, NULL, 0);
  return true;
}

// The launcher turns the picture, so the engine composes as it always does.
void renderer_compositor(FlutterCompositor *compositor) {}

int renderer_start(FlutterRendererConfig *renderer) {
  const char *path = getenv("LUNACY_PDK_FB");
  int fd = path ? open(path, O_RDWR | O_CREAT, 0600) : -1;
  if (fd < 0 || ftruncate(fd, width * height * 4)) return perror("framebuffer"), 1;
  pixels = mmap(NULL, width * height * 4, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  if (pixels == MAP_FAILED) return perror("mmap"), 1;
  int32_t mode[3] = {width, height, 32};
  send_message(1 /* LPDK_VIDEO_MODE */, 0, mode, sizeof mode);
  renderer->type = kSoftware;
  renderer->software.struct_size = sizeof renderer->software;
  renderer->software.surface_present_callback = present;
  return 0;
}
