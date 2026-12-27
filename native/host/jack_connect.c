#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include "jack.h"

int audio_connect(void) {
  const char *name = getenv("LUNACY_PDK_SOCKET");
  if (!name) return -1;
  struct sockaddr_un addr = {.sun_family = AF_UNIX};
  strncpy(addr.sun_path + 1, name, sizeof addr.sun_path - 2);
  int s = socket(AF_UNIX, SOCK_STREAM, 0);
  if (s < 0) return -1;
  if (connect(s, (struct sockaddr *)&addr, offsetof(struct sockaddr_un, sun_path) + 1 + strlen(name)) ||
      write(s, "A", 1) != 1)
    return close(s), -1;
  return s;
}
