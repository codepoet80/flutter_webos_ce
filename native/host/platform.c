#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "json.h"
#include "platform.h"

static char *copied;  // The copied text, still a JSON string as it came.
static char *reply;
static unsigned orientations;

unsigned platform_orientations(void) { return orientations; }

static void set_orientations(const char *list) {
  static const char *const names[] = {"DeviceOrientation.portraitUp", "DeviceOrientation.landscapeLeft",
                                      "DeviceOrientation.portraitDown", "DeviceOrientation.landscapeRight"};
  orientations = 0;
  const char *entry;
  for (int i = 0; (entry = json_element(list, i)); i++)
    for (int k = 0; k < 4; k++)
      if (json_is(entry, names[k])) orientations |= 1u << k;
}

const char *platform_receive(const char *message, size_t n) {
  char *json = malloc(n + 1);
  if (!json) abort();
  memcpy(json, message, n);
  json[n] = 0;
  const char *method = json_member(json, "method"), *args = json_member(json, "args"), *answer = NULL;
  if (json_is(method, "Clipboard.setData")) {
    const char *text = json_member(args, "text");
    free(copied);
    copied = text && *text == '"' ? strndup(text, json_after_value(text) - text) : NULL;
    answer = "[null]";
  } else if (json_is(method, "Clipboard.getData")) {
    answer = "[null]";
    if (copied) {
      size_t size = strlen(copied) + 16;
      reply = realloc(reply, size);
      if (!reply) abort();
      snprintf(reply, size, "[{\"text\":%s}]", copied);
      answer = reply;
    }
  } else if (json_is(method, "Clipboard.hasStrings")) {
    answer = copied && strcmp(copied, "\"\"") ? "[{\"value\":true}]" : "[{\"value\":false}]";
  } else if (json_is(method, "SystemChrome.setPreferredOrientations")) {
    set_orientations(args);
    answer = "[null]";
  }
  free(json);
  return answer;
}
