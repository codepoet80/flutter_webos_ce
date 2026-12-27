// Sound goes out through the launcher: each time it sends a byte, one period is
// mixed by the app and written back as 16-bit stereo.
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <unistd.h>
#include "jack.h"

#define PERIOD 1024
#define RATE 44100
#define CHANNELS 2

struct jack_port {
  char name[32];
  float samples[PERIOD];
};

struct jack_client {
  jack_port_t ports[CHANNELS];
  int count, socket, running;
  jack_callback process;
  void *arg;
  pthread_t thread;
};

int jack_client_name_size(void) { return 64; }

jack_client_t *jack_client_open(const char *name, int options, jack_status_t *status, ...) {
  if (status) *status = 0;
  jack_client_t *client = calloc(1, sizeof *client);
  if (client) client->socket = -1;
  return client;
}

int jack_client_close(jack_client_t *client) {
  jack_deactivate(client);
  free(client);
  return 0;
}

int jack_set_process_callback(jack_client_t *client, jack_callback process, void *arg) {
  client->process = process, client->arg = arg;
  return 0;
}

int jack_set_buffer_size_callback(jack_client_t *client, jack_callback changed, void *arg) { return 0; }
void jack_on_shutdown(jack_client_t *client, jack_shutdown shutdown, void *arg) {}
jack_nframes_t jack_get_sample_rate(jack_client_t *client) { return RATE; }
jack_nframes_t jack_get_buffer_size(jack_client_t *client) { return PERIOD; }
int jack_connect(jack_client_t *client, const char *from, const char *to) { return 0; }

// Two places to play to, and none to record from.
const char **jack_get_ports(jack_client_t *client, const char *name, const char *type, unsigned long flags) {
  if (!(flags & 1 /* JackPortIsInput */)) return NULL;
  const char **ports = calloc(CHANNELS + 1, sizeof *ports);
  if (ports) ports[0] = "launcher:left", ports[1] = "launcher:right";
  return ports;
}

void jack_free(void *pointer) { free(pointer); }

jack_port_t *jack_port_register(jack_client_t *client, const char *name, const char *type, unsigned long flags,
                                unsigned long size) {
  if (client->count == CHANNELS) return NULL;
  jack_port_t *port = &client->ports[client->count++];
  snprintf(port->name, sizeof port->name, "%s", name);
  return port;
}

const char *jack_port_name(const jack_port_t *port) { return port->name; }
void *jack_port_get_buffer(jack_port_t *port, jack_nframes_t frames) { return port->samples; }

static int16_t sample(float x) { return x > 1 ? 32767 : x < -1 ? -32767 : (int16_t)(x * 32767); }

static void *play(void *data) {
  jack_client_t *client = data;
  int16_t out[PERIOD * CHANNELS];
  char asked;
  while (read(client->socket, &asked, 1) == 1) {
    if (client->process) client->process(PERIOD, client->arg);
    for (int i = 0; i < PERIOD; i++)
      for (int c = 0; c < CHANNELS; c++) out[i * CHANNELS + c] = sample(client->ports[c].samples[i]);
    for (size_t done = 0; done < sizeof out;) {
      ssize_t sent = write(client->socket, (const char *)out + done, sizeof out - done);
      if (sent <= 0) return NULL;
      done += sent;
    }
  }
  return NULL;
}

int jack_activate(jack_client_t *client) {
  if (client->running) return 0;
  client->socket = audio_connect();
  if (client->socket < 0) return -1;
  if (pthread_create(&client->thread, NULL, play, client)) return close(client->socket), -1;
  client->running = 1;
  return 0;
}

int jack_deactivate(jack_client_t *client) {
  if (!client->running) return 0;
  shutdown(client->socket, SHUT_RDWR);  // Wakes the thread from its read.
  pthread_join(client->thread, NULL);
  close(client->socket);
  client->running = 0;
  return 0;
}
