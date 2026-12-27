// The part of the JACK API that miniaudio uses, answered by a stand-in that
// hands the sound to the launcher.
#pragma once
#include <stdint.h>

typedef struct jack_client jack_client_t;
typedef struct jack_port jack_port_t;
typedef uint32_t jack_nframes_t;
typedef int jack_status_t;
typedef int (*jack_callback)(jack_nframes_t frames, void *arg);
typedef void (*jack_shutdown)(void *arg);

jack_client_t *jack_client_open(const char *name, int options, jack_status_t *status, ...);
int jack_client_close(jack_client_t *client);
int jack_client_name_size(void);
int jack_set_process_callback(jack_client_t *client, jack_callback process, void *arg);
int jack_set_buffer_size_callback(jack_client_t *client, jack_callback changed, void *arg);
void jack_on_shutdown(jack_client_t *client, jack_shutdown shutdown, void *arg);
jack_nframes_t jack_get_sample_rate(jack_client_t *client);
jack_nframes_t jack_get_buffer_size(jack_client_t *client);
const char **jack_get_ports(jack_client_t *client, const char *name, const char *type, unsigned long flags);
int jack_activate(jack_client_t *client);
int jack_deactivate(jack_client_t *client);
int jack_connect(jack_client_t *client, const char *from, const char *to);
jack_port_t *jack_port_register(jack_client_t *client, const char *name, const char *type, unsigned long flags,
                                unsigned long size);
const char *jack_port_name(const jack_port_t *port);
void *jack_port_get_buffer(jack_port_t *port, jack_nframes_t frames);
void jack_free(void *pointer);

// A connection to the launcher that asks for sound, or -1.
int audio_connect(void);
