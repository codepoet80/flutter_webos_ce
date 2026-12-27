#include <string.h>
#include "json.h"

const char *json_space(const char *p) {
  while (*p == ' ' || *p == '\n' || *p == '\r' || *p == '\t') p++;
  return p;
}

static const char *after_string(const char *p) {
  for (p++; *p && *p != '"'; p++)
    if (*p == '\\' && p[1]) p++;
  return *p ? p + 1 : p;
}

const char *json_after_value(const char *p) {
  p = json_space(p);
  if (*p == '"') return after_string(p);
  int depth = 0;
  do {
    if (*p == '"') {
      p = after_string(p);
      continue;
    }
    if (*p == '{' || *p == '[') depth++;
    else if (*p == '}' || *p == ']') {
      if (!depth) return p;
      depth--;
    } else if (*p == ',' && !depth) {
      return p;
    }
    p++;
  } while (*p && (depth || (*p != ',' && *p != '}' && *p != ']')));
  return p;
}

// The value of [key] in the object at [p], or NULL.
const char *json_member(const char *p, const char *key) {
  if (!p || *(p = json_space(p)) != '{') return NULL;
  size_t n = strlen(key);
  for (p = json_space(p + 1); *p == '"';) {
    const char *name = p + 1;
    p = json_space(after_string(p));
    if (*p != ':') return NULL;
    const char *value = json_space(p + 1);
    if (!strncmp(name, key, n) && name[n] == '"') return value;
    p = json_space(json_after_value(value));
    if (*p == ',') p = json_space(p + 1);
  }
  return NULL;
}

// The [index]th value of the array at [p], or NULL.
const char *json_element(const char *p, int index) {
  if (!p || *(p = json_space(p)) != '[') return NULL;
  for (p = json_space(p + 1); *p && *p != ']'; index--) {
    if (!index) return p;
    p = json_space(json_after_value(p));
    if (*p == ',') p = json_space(p + 1);
  }
  return NULL;
}

int json_is(const char *p, const char *string) {
  size_t n = strlen(string);
  return p && *p == '"' && !strncmp(p + 1, string, n) && p[n + 1] == '"';
}
