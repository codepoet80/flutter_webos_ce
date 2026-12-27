#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "json.h"
#include "textinput.h"

// The field: its text in UTF-16, as the framework counts it, and the selection.
static uint16_t *text;
static int length, capacity, base, extent;
static int client, attached, multiline;
static char action[48] = "TextInputAction.done";
static int high;  // The first half of a character that comes in two keys.

static int number(const char *p, int otherwise) { return p ? atoi(p) : otherwise; }

// ---- the field

static void reserve(int n) {
  if (n <= capacity) return;
  capacity = n * 2 + 64;
  text = realloc(text, capacity * sizeof *text);
  if (!text) abort();
}

static void append(int unit) {
  reserve(length + 1);
  text[length++] = unit;
}

static void append_character(int c) {
  if (c > 0xFFFF) append(0xD800 + ((c - 0x10000) >> 10)), c = 0xDC00 + ((c - 0x10000) & 0x3FF);
  append(c);
}

// Replaces the text with the JSON string at [p], which is in UTF-8.
static void set_text(const char *p) {
  length = 0;
  if (!p || *p != '"') return;
  for (p++; *p && *p != '"';) {
    unsigned char c = *p++;
    if (c == '\\' && *p) {
      char e = *p++;
      if (e == 'u') {
        char hex[5] = {0};
        strncpy(hex, p, 4);
        p += strlen(hex);
        append(strtol(hex, NULL, 16));
      } else {
        append(e == 'n' ? '\n' : e == 't' ? '\t' : e == 'r' ? '\r' : e == 'b' ? '\b' : e == 'f' ? '\f' : e);
      }
      continue;
    }
    int more = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
    int value = more ? c & (0x3F >> more) : c;
    for (; more && (*p & 0xC0) == 0x80; more--) value = value << 6 | (*p++ & 0x3F);
    append_character(value);
  }
}

static int low_half(int i) { return i > 0 && i < length && (text[i] & 0xFC00) == 0xDC00 && (text[i - 1] & 0xFC00) == 0xD800; }

// The place a character before or after [i].
static int before(int i) { return i <= 0 ? 0 : low_half(i - 1) ? i - 2 : i - 1; }
static int after(int i) { return i >= length ? length : low_half(i + 1) ? i + 2 : i + 1; }

// Puts [units] in place of what lies between [from] and [to], with the cursor after.
static void replace(int from, int to, const uint16_t *units, int n) {
  reserve(length - (to - from) + n);
  memmove(text + from + n, text + to, (length - to) * sizeof *text);
  if (n) memcpy(text + from, units, n * sizeof *text);
  length += n - (to - from);
  base = extent = from + n;
}

// ---- writing to the framework

static char *out;
static size_t out_length, out_capacity;

static void put(const char *bytes, size_t n) {
  if (out_length + n > out_capacity) {
    out_capacity = (out_length + n) * 2 + 256;
    out = realloc(out, out_capacity);
    if (!out) abort();
  }
  memcpy(out + out_length, bytes, n);
  out_length += n;
}

static void say(const char *string) { put(string, strlen(string)); }

static void put_text(void) {
  for (int i = 0; i < length; i++) {
    unsigned c = text[i];
    if ((c & 0xFC00) == 0xD800 && i + 1 < length && (text[i + 1] & 0xFC00) == 0xDC00)
      c = 0x10000 + ((c - 0xD800) << 10) + (text[++i] - 0xDC00);
    char bytes[8];
    if (c == '"' || c == '\\') {
      bytes[0] = '\\', bytes[1] = c;
      put(bytes, 2);
    } else if (c < 0x20 || (c >= 0xD800 && c < 0xE000)) {
      put(bytes, snprintf(bytes, sizeof bytes, "\\u%04x", c));
    } else if (c < 0x80) {
      bytes[0] = c;
      put(bytes, 1);
    } else {
      int more = c < 0x800 ? 1 : c < 0x10000 ? 2 : 3;
      bytes[0] = (0xFF00 >> (more + 1)) | (c >> (6 * more));
      for (int k = 1; k <= more; k++) bytes[k] = 0x80 | ((c >> (6 * (more - k))) & 0x3F);
      put(bytes, more + 1);
    }
  }
}

static void report(textinput_send send) {
  char part[200];
  out_length = 0;
  snprintf(part, sizeof part, "{\"method\":\"TextInputClient.updateEditingState\",\"args\":[%d,{\"text\":\"", client);
  say(part);
  put_text();
  snprintf(part, sizeof part,
           "\",\"selectionBase\":%d,\"selectionExtent\":%d,\"selectionAffinity\":\"TextAffinity.downstream\","
           "\"selectionIsDirectional\":false,\"composingBase\":-1,\"composingExtent\":-1}]}",
           base, extent);
  say(part);
  send(out, out_length);
}

static void perform(textinput_send send) {
  char part[200];
  snprintf(part, sizeof part, "{\"method\":\"TextInputClient.performAction\",\"args\":[%d,\"%s\"]}", client, action);
  send(part, strlen(part));
}

// ---- what comes in

static void set_client(const char *args) {
  const char *config = json_element(args, 1);
  client = number(json_element(args, 0), 0);
  attached = 1;
  length = base = extent = high = 0;
  multiline = json_is(json_member(json_member(config, "inputType"), "name"), "TextInputType.multiline");
  const char *wanted = json_member(config, "inputAction");
  if (wanted && *wanted == '"')
    snprintf(action, sizeof action, "%.*s", (int)(json_after_value(wanted) - wanted - 2), wanted + 1);
}

static int place(const char *p) {
  int i = number(p, -1);
  return i < 0 || i > length ? length : i;
}

int textinput_receive(const char *message, size_t n) {
  char *json = malloc(n + 1);
  if (!json) abort();
  memcpy(json, message, n);
  json[n] = 0;
  const char *method = json_member(json, "method"), *args = json_member(json, "args");
  int keyboard = -1;
  if (json_is(method, "TextInput.setClient")) {
    set_client(args);
  } else if (json_is(method, "TextInput.setEditingState")) {
    set_text(json_member(args, "text"));
    base = place(json_member(args, "selectionBase"));
    extent = place(json_member(args, "selectionExtent"));
  } else if (json_is(method, "TextInput.show")) {
    keyboard = 1;
  } else if (json_is(method, "TextInput.hide")) {
    keyboard = 0;
  } else if (json_is(method, "TextInput.clearClient")) {
    attached = 0, keyboard = 0;
  }
  free(json);
  return keyboard;
}

void textinput_key(int sym, int unicode, textinput_send send) {
  if (!attached) return;
  int from = base < extent ? base : extent, to = base < extent ? extent : base;
  if (sym == 8 /* backspace */ || sym == 127 /* delete */) {
    if (from == to) {
      if (sym == 8) from = before(from);
      else to = after(to);
    }
    if (from == to) return report(send);
    replace(from, to, NULL, 0);
  } else if (sym == 276 /* left */ || sym == 275 /* right */) {
    base = extent = from != to ? (sym == 276 ? from : to) : sym == 276 ? before(from) : after(to);
  } else if (sym == 278 /* home */ || sym == 279 /* end */) {
    base = extent = sym == 278 ? 0 : length;
  } else if (sym == 13 /* return */ || sym == 271 /* keypad enter */) {
    if (multiline) {
      uint16_t line = '\n';
      replace(from, to, &line, 1);
      report(send);
    }
    return perform(send);
  } else if (unicode >= 32) {
    uint16_t units[2] = {unicode, 0};
    int count = 1;
    if ((unicode & 0xFC00) == 0xD800) {
      high = unicode;  // Wait for the other half.
      return;
    }
    if ((unicode & 0xFC00) == 0xDC00 && high) units[0] = high, units[1] = unicode, count = 2;
    if (unicode > 0xFFFF) {
      units[0] = 0xD800 + ((unicode - 0x10000) >> 10), units[1] = 0xDC00 + ((unicode - 0x10000) & 0x3FF), count = 2;
    }
    high = 0;
    replace(from, to, units, count);
  } else {
    return;
  }
  report(send);
}

int keyboard_height(int height, int dpi) {
  int tall = (dpi > 0 ? dpi : 132 /* a TouchPad */) * 500 / 254;
  return tall < height / 2 ? tall : height / 2;
}
