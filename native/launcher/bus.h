// Calls to webOS's service bus, for the Flutter program.
#pragma once
#include <stddef.h>
#include <stdint.h>

struct pollfd;

enum { BUS_FDS = 17 };  // The most descriptors bus_fds gives.
enum { BUS_MESSAGE = 4096 };  // The longest request or reply.

// PDL_ServiceCallWithCallback and PDL_GetParamJson.
typedef int (*bus_callback)(void *parms, void *user);
typedef int (*bus_call)(const char *uri, const char *payload, bus_callback callback, void *user, int once);
typedef const char *(*bus_json)(void *parms);

// A reply, "id\njson".
typedef void (*bus_reply)(const char *message, size_t length);

// [call] and [json] are PDL's, or NULL. [luna_send] is used where PDL will not make a call, as in Lunacy.
void bus_start(bus_call call, bus_json json, const char *app_id, const char *luna_send);
// [message] is "id\nsubscribe\nuri\npayload"; subscribe is 1 to keep hearing of changes.
void bus_request(const char *message, size_t length, bus_reply reply);
int bus_fds(struct pollfd *fds);
void bus_receive(bus_reply reply);
// Ends every call, when the Flutter program that made them has.
void bus_stop(void);
