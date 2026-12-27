// What the vendored GL client needs from a header of this name.
#pragma once
#include <errno.h>
#include <stddef.h>
#include <unistd.h>

// Exactly n bytes from fd, through interruptions; -1 on an error or the end of the stream.
static int read_all(int fd, void *bytes, size_t n) {
  char *to = bytes;
  for (size_t done = 0; done < n;) {
    ssize_t got = read(fd, to + done, n - done);
    if (got > 0) done += (size_t)got;
    else if (got == 0 || errno != EINTR) return -1;
  }
  return 0;
}
