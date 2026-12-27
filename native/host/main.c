#include <poll.h>
#include <pthread.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include "host.h"
#include "layout.h"
#include "platform.h"
#include "spin.h"
#include "tasks.h"
#include "textinput.h"

int width = 1024, height = 768;
int turn;
double short_of_turn;
static int held, keyboard_up, turned_from;
static uint64_t started, turn_began;  // turn_began is 0 while no turn is animated.
static int dpi;
static int sock = -1, wake[2];
static FlutterEngine engine;
static pthread_t main_thread;
static pthread_mutex_t sending = PTHREAD_MUTEX_INITIALIZER;

static int io_all(int fd, void *p, size_t n, int writing) {
  char *c = p;
  while (n) {
    ssize_t r = writing ? write(fd, c, n) : read(fd, c, n);
    if (r <= 0) return -1;
    c += r, n -= r;
  }
  return 0;
}

void send_message(uint32_t type, uint32_t a, const void *bytes, uint32_t length) {
  uint32_t header[3] = {type, a, length};
  pthread_mutex_lock(&sending);
  io_all(sock, header, sizeof header, 1);
  if (length) io_all(sock, (void *)bytes, length, 1);
  pthread_mutex_unlock(&sending);
}

int connect_launcher(const char *hello) {
  const char *name = getenv("LUNACY_PDK_SOCKET");
  if (!name) return -1;
  struct sockaddr_un addr = {.sun_family = AF_UNIX};
  strncpy(addr.sun_path + 1, name, sizeof addr.sun_path - 2);
  int s = socket(AF_UNIX, SOCK_STREAM, 0);
  if (connect(s, (struct sockaddr *)&addr, offsetof(struct sockaddr_un, sun_path) + 1 + strlen(name))) return perror("connect"), -1;
  io_all(s, (void *)hello, 1, 1);
  return s;
}

static bool on_main(void *data) { return pthread_equal(pthread_self(), main_thread); }

static void post_task(FlutterTask task, uint64_t at, void *data) {
  tasks_add(task, at);
  char c = 0;
  if (write(wake[1], &c, 1) != 1) perror("wake");
}

// Runs what is due and returns how long to sleep, in ms.
static int run_tasks(void) {
  FlutterTask task;
  uint64_t next;
  while (tasks_take(FlutterEngineGetCurrentTime(), &task, &next)) FlutterEngineRunTask(engine, &task);
  if (!next) return -1;
  uint64_t now = FlutterEngineGetCurrentTime();
  return next > now ? (next - now) / 1000000 + 1 : 0;
}

static void log_message(const char *tag, const char *message, void *data) { printf("%s: %s\n", tag, message); }

static void to_framework(const char *channel, const char *message, size_t length) {
  FlutterPlatformMessage m = {
      .struct_size = sizeof m, .channel = channel, .message = (const uint8_t *)message, .message_size = length};
  FlutterEngineSendPlatformMessage(engine, &m);
}

static void to_text_field(const char *message, size_t length) { to_framework("flutter/textinput", message, length); }

// The size the app sees, and how much of the screen's bottom the keyboard
// covers: on a turned picture that is one of its other sides.
static void send_metrics(void) {
  int across = turn & 1 ? height : width, down = turn & 1 ? width : height;
  double covered = keyboard_up ? keyboard_height(height, dpi) : 0;
  FlutterWindowMetricsEvent metrics = {
      .struct_size = sizeof metrics, .width = across, .height = down,
      .pixel_ratio = pixel_ratio(width, height, dpi),
      .physical_view_inset_top = turn == 2 ? covered : 0, .physical_view_inset_right = turn == 3 ? covered : 0,
      .physical_view_inset_bottom = turn == 0 ? covered : 0, .physical_view_inset_left = turn == 1 ? covered : 0};
  FlutterEngineSendWindowMetricsEvent(engine, &metrics);
}

// Moves a turn's animation on. Returns how long to sleep, at most [wait] ms.
static int animate(int wait) {
  if (!turn_began) return wait;
  double t = (FlutterEngineGetCurrentTime() - turn_began) / (SPIN_SECONDS * 1e9);
  short_of_turn = spin_degrees(turned_from, turn, t);
  if (t >= 1) turn_began = 0;
  FlutterEngineScheduleFrame(engine);  // The last one too, so that it ends square.
  return wait >= 0 && wait < 16 ? wait : 16;
}

// Draws the way the device is held, as far as the app allows.
static void settle(void) {
  int next = turn_to_use(platform_orientations(), held, turn, width > height, keyboard_up);
  if (next == turn) return;
  // How the app first comes up is not a turn to watch.
  if (FlutterEngineGetCurrentTime() - started > 2000000000u) {
    turned_from = turn, turn_began = FlutterEngineGetCurrentTime();
    short_of_turn = spin_degrees(turned_from, next, 0);
  }
  turn = next;
  send_message(102 /* turn */, turn, NULL, 0);
  send_metrics();
}

// What the framework asks of the system. What is not answered here gets the empty reply that says there is nothing here.
static void platform_message(const FlutterPlatformMessage *m, void *data) {
  const char *reply = NULL;
  if (!strcmp(m->channel, "flutter/textinput")) {
    int keyboard = textinput_receive((const char *)m->message, m->message_size);
    if (keyboard >= 0) send_message(100 /* keyboard */, keyboard, NULL, 0), keyboard_up = keyboard, send_metrics(), settle();
    reply = "[null]";
  } else if (!strcmp(m->channel, "flutter/platform")) {
    reply = platform_receive((const char *)m->message, m->message_size);
    settle();
  } else if (!strcmp(m->channel, "flutter_webos/bus") && m->message_size <= 4096) {
    send_message(101 /* bus */, 0, m->message, m->message_size);
    reply = "ok";
  }
  if (m->response_handle)
    FlutterEngineSendPlatformMessageResponse(engine, m->response_handle, (const uint8_t *)reply,
                                             reply ? strlen(reply) : 0);
}

// Whether the app's card is the one in front, as Flutter's lifecycle has it.
static void in_front(int front) {
  const char *state = front ? "AppLifecycleState.resumed" : "AppLifecycleState.paused";
  to_framework("flutter/lifecycle", state, strlen(state));
}

static void key(const int32_t *p) {
  if (p[0] == 27 /* Escape, which webOS's back gesture sends */) {
    static const char back[] = "{\"method\":\"popRoute\",\"args\":null}";
    to_framework("flutter/navigation", back, sizeof back - 1);
  } else {
    textinput_key(p[0], p[1], to_text_field);
  }
}

static void touch(int finger, const int32_t *p) {
  static int down[10];
  if (finger < 0 || finger > 9) return;
  FlutterPointerEvent e = {.struct_size = sizeof e};
  e.phase = p[0] == 0 ? kDown : p[0] == 1 ? kMove : kUp;
  e.timestamp = FlutterEngineGetCurrentTime() / 1000;
  turn_point(turn, width, height, p[1], p[2], &e.x, &e.y);
  e.device = finger;
  e.device_kind = kFlutterPointerDeviceKindTouch;
  if (e.phase == kDown && !down[finger]) {
    FlutterPointerEvent add = e;
    add.phase = kAdd;
    FlutterEngineSendPointerEvent(engine, &add, 1);
    down[finger] = 1;
  }
  FlutterEngineSendPointerEvent(engine, &e, 1);
  if (e.phase == kUp) {
    e.phase = kRemove;
    FlutterEngineSendPointerEvent(engine, &e, 1);
    down[finger] = 0;
  }
}

int main(void) {
  setvbuf(stdout, NULL, _IONBF, 0);
  setvbuf(stderr, NULL, _IONBF, 0);
  if (getenv("FLUTTER_WEBOS_SCREEN_W")) width = atoi(getenv("FLUTTER_WEBOS_SCREEN_W"));
  if (getenv("FLUTTER_WEBOS_SCREEN_H")) height = atoi(getenv("FLUTTER_WEBOS_SCREEN_H"));
  if (getenv("FLUTTER_WEBOS_DPI")) dpi = atoi(getenv("FLUTTER_WEBOS_DPI"));
  if ((sock = connect_launcher("V")) < 0) return puts("host: not started by the launcher"), 1;
  FlutterRendererConfig renderer = {0};
  if (renderer_start(&renderer)) return 1;

  main_thread = pthread_self();
  if (pipe(wake)) return 1;
  FlutterTaskRunnerDescription platform = {
      .struct_size = sizeof platform, .runs_task_on_current_thread_callback = on_main,
      .post_task_callback = post_task, .identifier = 1};
  FlutterCustomTaskRunners runners = {.struct_size = sizeof runners, .platform_task_runner = &platform};
  FlutterEngineAOTDataSource source = {.type = kFlutterEngineAOTDataSourceTypeElfPath, .elf_path = "app.so"};
  FlutterEngineAOTData aot = NULL;
  // Without app.so the package is a debug one: the Dart VM compiles the kernel in the assets, and
  // its service listens for `flutter attach` on any free port, behind the address it logs.
  int debug = access("app.so", F_OK) != 0;
  if (!debug && FlutterEngineCreateAOTData(&source, &aot)) return puts("host: cannot load app.so"), 1;
  static const char *const switches[] = {"flutter_webos", "--vm-service-port=0", "--enable-dart-profiling"};
  static FlutterCompositor compositor;
  renderer_compositor(&compositor);
  FlutterProjectArgs args = {
      .compositor = compositor.struct_size ? &compositor : NULL,
      .struct_size = sizeof args, .assets_path = "flutter_assets", .icu_data_path = "icudtl.dat",
      .aot_data = aot, .command_line_argc = debug ? 3 : 0, .command_line_argv = switches, .log_message_callback = log_message, .platform_message_callback = platform_message, .custom_task_runners = &runners};
  int result = FlutterEngineRun(FLUTTER_ENGINE_VERSION, &renderer, &args, NULL, &engine);
  printf("host: engine run %d\n", result);
  if (result) return 1;
  started = FlutterEngineGetCurrentTime();
  send_metrics();

  for (;;) {
    struct pollfd fds[2] = {{sock, POLLIN}, {wake[0], POLLIN}};
    poll(fds, 2, animate(run_tasks()));
    char drain[64];
    if (fds[1].revents && read(wake[0], drain, sizeof drain) < 0) break;
    if (!fds[0].revents) continue;
    uint32_t h[3];
    uint8_t payload[4096];
    if (io_all(sock, h, sizeof h, 0) || h[2] > sizeof payload || io_all(sock, payload, h[2], 0)) break;
    if (h[0] == 20 /* LPDK_TOUCH */) touch(h[1], (const int32_t *)payload);
    if (h[0] == 21 /* LPDK_KEY */ && h[1]) key((const int32_t *)payload);
    if (h[0] == 22 /* LPDK_QUIT */) break;
    if (h[0] == 23) in_front(h[1]);
    if (h[0] == 24) held = h[1] & 3, settle();
    if (h[0] == 101 /* bus reply */) to_framework("flutter_webos/bus", (const char *)payload, h[2]);
  }
  FlutterEngineShutdown(engine);
  return 0;
}
