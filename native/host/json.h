// Reading JSON: each function takes and returns a place in a NUL-terminated string.
#pragma once

const char *json_space(const char *p);
const char *json_after_value(const char *p);
// The value of [key] in the object at [p], or NULL.
const char *json_member(const char *p, const char *key);
// The [index]th value of the array at [p], or NULL.
const char *json_element(const char *p, int index);
int json_is(const char *p, const char *string);
