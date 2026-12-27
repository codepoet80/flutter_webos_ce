// What the framework asks on flutter/platform: the clipboard, which holds text
// for this app alone, and the orientations it allows.
#pragma once
#include <stddef.h>

// The reply to a message, or NULL for one that is not handled.
const char *platform_receive(const char *message, size_t length);

// The orientations the app asked for, a bit for each in the order portraitUp,
// landscapeLeft, portraitDown, landscapeRight; 0 is any.
unsigned platform_orientations(void);
