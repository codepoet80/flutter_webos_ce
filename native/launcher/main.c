#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <gnu/libc-version.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <sys/utsname.h>
#include <unistd.h>
#include "bus.h"
#include "launcher.h"

int lunacy, dpi;
char media[256] = "/media/internal";
char app_id[128] = "flutter-app", log_path[256];

static void *pdl;

// The on-screen keyboard, which webOS's own library shows and hides.
void keyboard(int on) {
  int (*set)(int) = pdl ? (int (*)(int))dlsym(pdl, "PDL_SetKeyboardState") : NULL;
  if (set) set(on);
  else say("launcher: there is no keyboard to %s", on ? "show" : "hide");
}

void bus_begin(void) {
  bus_start(pdl ? (bus_call)dlsym(pdl, "PDL_ServiceCallWithCallback") : NULL,
            pdl ? (bus_json)dlsym(pdl, "PDL_GetParamJson") : NULL, app_id, "/usr/bin/luna-send");
}

// Lunacy stands a folder of its own in for /media/internal with a preload that the Flutter
// programs cannot load, so they are told where it really is.
static void find_media(void) {
  int fd = open("/media/internal", O_RDONLY);
  if (fd < 0) return;
  char link[40], real[sizeof media];
  snprintf(link, sizeof link, "/proc/self/fd/%d", fd);
  int n = readlink(link, real, sizeof real - 1);
  close(fd);
  if (n > 0) real[n] = 0, memcpy(media, real, n + 1);
}

static void read_app_id(void) {
  char json[4096];
  int fd = open("appinfo.json", O_RDONLY);
  if (fd < 0) return;
  int n = read(fd, json, sizeof json - 1);
  close(fd);
  if (n <= 0) return;
  json[n] = 0;
  char *at = strstr(json, "\"id\":\"");
  if (!at) return;
  at += 6;
  size_t length = strcspn(at, "\"");
  if (length && length < sizeof app_id) memcpy(app_id, at, length), app_id[length] = 0;
}

static void open_log(void) {
  const char *folders[] = {"/media/internal", "/tmp"};
  for (int i = 0; i < 2; i++) {
    snprintf(log_path, sizeof log_path, "%s/%s.log", folders[i], app_id);
    char previous[sizeof log_path + 8];
    snprintf(previous, sizeof previous, "%s.old", log_path);
    rename(log_path, previous);  // The last start's, which may have crashed.
    int fd = open(log_path, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND, 0644);
    if (fd >= 0) {
      dup2(fd, 1), dup2(fd, 2);
      if (fd > 2) close(fd);
      return;
    }
  }
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  signal(SIGPIPE, SIG_IGN);
  char folder[512];
  snprintf(folder, sizeof folder, "%s", argv[0]);
  char *slash = strrchr(folder, '/');
  if (slash) {
    *slash = 0;
    if (chdir(folder)) {}
  }
  read_app_id();
  open_log();
  lunacy = getenv("LUNACY_PDK_REEXEC") != NULL;

  struct utsname u;
  uname(&u);
  say("launcher: %s %s %s, glibc %s%s", u.sysname, u.release, u.machine, gnu_get_libc_version(), lunacy ? ", Lunacy" : "");
  find_media();
  say("launcher: the user's files are in %s", media);
  const char *programs[] = {"lib/ld", "flutter_host", "host_sw"};
  for (int i = 0; i < 3; i++)
    if (chmod(programs[i], 0755)) say("launcher: cannot make %s executable", programs[i]);

  pdl = dlopen("libpdl.so", RTLD_NOW);
  if (pdl) {
    int (*init)(unsigned) = (int (*)(unsigned))dlsym(pdl, "PDL_Init");
    if (init) init(0);
    struct { int width, height, x_dpi, y_dpi; double aspect; } screen = {0};
    int (*metrics)(void *) = (int (*)(void *))dlsym(pdl, "PDL_GetScreenMetrics");
    if (metrics && !metrics(&screen)) dpi = screen.y_dpi;
    say("launcher: %d dots an inch", dpi);
  }
  if (screen_open()) return 1;

  struct sockaddr_un addr = {.sun_family = AF_UNIX};
  snprintf(addr.sun_path + 1, sizeof addr.sun_path - 2, "flutter_webos_ce.%d", getpid());
  int server = socket(AF_UNIX, SOCK_STREAM, 0);
  if (bind(server, (struct sockaddr *)&addr, offsetof(struct sockaddr_un, sun_path) + 1 + strlen(addr.sun_path + 1)) ||
      listen(server, 4))
    say("launcher: cannot listen on its socket");

  // A GPU run that took the whole app down is not tried again: that launch draws in software.
  char state[200];
  snprintf(state, sizeof state, "/media/internal/.%s.state", app_id);
  int result = FAILED;
  if (access("software", F_OK) == 0) {
    say("launcher: this app is set to draw in software");
  } else if (access(state, F_OK) == 0) {
    say("launcher: the last start with the GPU did not finish, so this one skips it");
    unlink(state);
  } else {
    close(open(state, O_WRONLY | O_CREAT, 0644));
    result = program_run(server, "./flutter_host", 0, state);
    unlink(state);
  }
  if (result == FAILED) result = program_run(server, "./host_sw", 1, NULL);
  if (result != FAILED) return 0;
  say("launcher: the app could not start. Please report it, with this log and your device, at "
      "https://github.com/hanskokx/flutter_webos_ce/issues");

  while (!input_poll(-1)) {
    screen_failed();
    usleep(100000);
  }
  return 0;
}
