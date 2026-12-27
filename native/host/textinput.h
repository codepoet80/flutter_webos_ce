// The text field being typed in: the host's side of Flutter's text input channel.
#include <stddef.h>

typedef void (*textinput_send)(const char *message, size_t length);

// Takes a message from the framework on flutter/textinput. Returns 1 when the
// keyboard should show, 0 when it should hide, and -1 to leave it as it is.
int textinput_receive(const char *message, size_t length);

// A key pressed, as SDL 1.2 names it. What it does to the field is sent back to
// the framework through [send].
void textinput_key(int sym, int unicode, textinput_send send);
