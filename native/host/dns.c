// Host names under Lunacy. glibc reads /etc/resolv.conf, which Android does not have, and
// Lunacy writes the network's nameservers into its webOS root instead. Its preload points other
// apps at them, but cannot load into this hard-float process. The executable's getaddrinfo
// comes before libc's, so the engine's lookups go through here.
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <dlfcn.h>
#include <netdb.h>
#include <netinet/in.h>
#include <resolv.h>
#include <stdio.h>
#include <stdlib.h>

// Points this thread's resolver at the nameservers of the webOS root, read again each time:
// they change with the network.
static void webos_nameservers(const char *root) {
  char path[512], line[256];
  snprintf(path, sizeof path, "%s/etc/resolv.conf", root);
  FILE *file = fopen(path, "r");
  if (!file) return;
  if (!(_res.options & RES_INIT)) res_init();
  int count = 0;
  while (count < MAXNS && fgets(line, sizeof line, file)) {
    char address[64];
    struct in_addr found;
    if (sscanf(line, " nameserver %63s", address) != 1 || inet_pton(AF_INET, address, &found) != 1) continue;
    _res.nsaddr_list[count].sin_family = AF_INET;
    _res.nsaddr_list[count].sin_port = htons(53);
    _res.nsaddr_list[count].sin_addr = found;
    count++;
  }
  fclose(file);
  if (count) _res.nscount = count;
}

int getaddrinfo(const char *node, const char *service, const struct addrinfo *hints, struct addrinfo **result) {
  static int (*real)(const char *, const char *, const struct addrinfo *, struct addrinfo **);
  if (!real) real = (int (*)(const char *, const char *, const struct addrinfo *, struct addrinfo **))dlsym(RTLD_NEXT, "getaddrinfo");
  // Set only by Lunacy: a device has its own resolv.conf.
  const char *root = getenv("LUNACY_PDK_ROOT");
  if (root && node) webos_nameservers(root);
  return real(node, service, hints, result);
}
