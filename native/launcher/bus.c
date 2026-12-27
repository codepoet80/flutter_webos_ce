#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include "bus.h"

static bus_call pdl_call;
static bus_json pdl_json;
static const char *app, *luna_send;

// PDL answers on a thread of its own, through this pipe: one write a reply, a length and then
// its text, which a pipe keeps whole up to PIPE_BUF.
static int answers[2] = {-1, -1};

// A luna-send under way, and the line it is printing.
static struct call {
  int fd, id, n;
  pid_t child;
  char line[BUS_MESSAGE];
} calls[BUS_FDS - 1];

static void answer(bus_reply reply, int id, const char *json, size_t length) {
  char message[BUS_MESSAGE];
  int head = snprintf(message, sizeof message, "%d\n", id);
  if (head + length > sizeof message) {
    json = "{\"returnValue\":false,\"errorText\":\"The reply is too long.\"}";
    length = strlen(json);
  }
  memcpy(message + head, json, length);
  reply(message, head + length);
}

static void refuse(bus_reply reply, int id, const char *why) {
  char json[128];
  answer(reply, id, json, snprintf(json, sizeof json, "{\"returnValue\":false,\"errorText\":\"%s\"}", why));
}

static int heard(void *parms, void *user) {
  int id = (intptr_t)user;
  const char *json = pdl_json(parms);
  if (!json) return 1;
  struct { uint32_t length; char text[4000]; } record;
  size_t length = strlen(json);
  if (length > sizeof record.text - 16) json = "{\"returnValue\":false,\"errorText\":\"The reply is too long.\"}", length = strlen(json);
  int head = snprintf(record.text, sizeof record.text, "%d\n", id);
  memcpy(record.text + head, json, length);
  record.length = head + length;
  if (write(answers[1], &record, sizeof record.length + record.length) < 0) return 0;
  return 1;
}

void bus_start(bus_call call, bus_json json, const char *app_id, const char *luna) {
  pdl_call = json ? call : NULL, pdl_json = json, app = app_id, luna_send = luna;
  if (pipe(answers)) answers[0] = answers[1] = -1, pdl_call = NULL;
}

static void run_luna_send(int id, int subscribe, char *uri, char *payload, bus_reply reply) {
  struct call *c = NULL;
  for (int i = 0; i < BUS_FDS - 1 && !c; i++)
    if (!calls[i].child) c = &calls[i];
  int out[2];
  if (!c || pipe(out)) {
    refuse(reply, id, "Too many calls at once.");
    return;
  }
  pid_t child = fork();
  if (!child) {
    char *args[] = {(char *)luna_send, "-n", subscribe ? "1000000" : "1", "-a", (char *)app, uri, payload, NULL};
    dup2(out[1], 1), close(out[0]), close(out[1]);
    // Lunacy's luna-send is a script for Android's own shell, which cannot load what the
    // launcher was started with; a device never gets here.
    unsetenv("LD_PRELOAD"), unsetenv("LD_LIBRARY_PATH");
    execv(luna_send, args);
    _exit(127);
  }
  close(out[1]);
  if (child < 0) {
    close(out[0]);
    refuse(reply, id, "Cannot run luna-send.");
    return;
  }
  c->fd = out[0], c->id = id, c->n = 0, c->child = child;
}

void bus_request(const char *message, size_t length, bus_reply reply) {
  char copy[BUS_MESSAGE + 1];
  if (length > BUS_MESSAGE) return;
  memcpy(copy, message, length);
  copy[length] = 0;
  char *subscribe = strchr(copy, '\n');
  char *uri = subscribe ? strchr(subscribe + 1, '\n') : NULL;
  char *payload = uri ? strchr(uri + 1, '\n') : NULL;
  if (!payload) return;
  *subscribe++ = 0, *uri++ = 0, *payload++ = 0;
  int id = strtol(copy, NULL, 10), again = *subscribe == '1';
  if (strncmp(uri, "palm://", 7) && strncmp(uri, "luna://", 7)) {
    refuse(reply, id, "Not a service address.");
    return;
  }
  if (pdl_call && !pdl_call(uri, payload, heard, (void *)(intptr_t)id, !again)) return;
  run_luna_send(id, again, uri, payload, reply);
}

int bus_fds(struct pollfd *fds) {
  int n = 0;
  if (answers[0] >= 0) fds[n++] = (struct pollfd){answers[0], POLLIN};
  for (int i = 0; i < BUS_FDS - 1; i++)
    if (calls[i].child) fds[n++] = (struct pollfd){calls[i].fd, POLLIN};
  return n;
}

static void finish(struct call *c) {
  close(c->fd);
  kill(c->child, SIGKILL);
  waitpid(c->child, NULL, 0);
  c->child = 0;
}

void bus_receive(bus_reply reply) {
  struct pollfd fds[BUS_FDS];
  int n = bus_fds(fds);
  if (poll(fds, n, 0) <= 0) return;
  for (int i = 0; i < n; i++) {
    if (!fds[i].revents) continue;
    if (fds[i].fd == answers[0]) {
      uint32_t length;
      char text[BUS_MESSAGE];
      if (read(answers[0], &length, sizeof length) == sizeof length && length <= sizeof text &&
          read(answers[0], text, length) == (int)length)
        reply(text, length);
      continue;
    }
    for (int j = 0; j < BUS_FDS - 1; j++) {
      struct call *c = &calls[j];
      if (!c->child || c->fd != fds[i].fd) continue;
      char data[512];
      int got = read(c->fd, data, sizeof data);
      for (int k = 0; k < got; k++) {
        if (data[k] != '\n') {
          if (c->n < (int)sizeof c->line) c->line[c->n++] = data[k];
          continue;
        }
        // Anything else luna-send prints is not a reply.
        if (c->n && c->line[0] == '{') answer(reply, c->id, c->line, c->n);
        c->n = 0;
      }
      if (got <= 0) finish(c);
    }
  }
}

void bus_stop(void) {
  for (int i = 0; i < BUS_FDS - 1; i++)
    if (calls[i].child) finish(&calls[i]);
  if (answers[0] >= 0) close(answers[0]), close(answers[1]), answers[0] = answers[1] = -1;
}
