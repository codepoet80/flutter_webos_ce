// The Flutter program: hosts the engine and speaks Lunacy's PDK protocol to the launcher.
#pragma once
#include <stddef.h>
#include <stdint.h>
#include "embedder.h"

extern int width, height;  // The screen's.
extern int turn;           // Quarter turns of what is drawn against it.

int connect_launcher(const char *hello);
void send_message(uint32_t type, uint32_t a, const void *bytes, uint32_t length);
// Each renderer tells the launcher the video mode and fills in the engine's configuration.
// Returns 0 on success.
int renderer_start(FlutterRendererConfig *renderer);
