#include <stdarg.h>
#include <stdio.h>
#include <sys/time.h>
#include <unistd.h>
#include "launcher.h"

// gettimeofday, not clock_gettime: the TouchPad's glibc 2.8 has the latter only in librt.
double now(void) {
  struct timeval t;
  gettimeofday(&t, NULL);
  return t.tv_sec + t.tv_usec / 1e6;
}

// Standard output is the log file once it is open.
void say(const char *format, ...) {
  static double started;
  if (!started) started = now();
  char line[1024];
  int n = snprintf(line, sizeof line, "%7.1f ", now() - started);
  va_list args;
  va_start(args, format);
  n += vsnprintf(line + n, sizeof line - n - 1, format, args);
  va_end(args);
  if (n > (int)sizeof line - 2) n = sizeof line - 2;
  line[n++] = '\n';
  if (write(1, line, n) == n) fdatasync(1);
}

int io_all(int fd, void *bytes, size_t n, int writing) {
  char *c = bytes;
  while (n) {
    ssize_t r = writing ? write(fd, c, n) : read(fd, c, n);
    if (r <= 0) return -1;
    c += r, n -= r;
  }
  return 0;
}
