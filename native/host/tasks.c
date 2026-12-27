#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include "tasks.h"

typedef struct { FlutterTask task; uint64_t at; } Entry;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static Entry *entries;  // By time, and by arrival within one time.
static size_t count, capacity;

void tasks_add(FlutterTask task, uint64_t at) {
  pthread_mutex_lock(&lock);
  if (count == capacity) {
    size_t more = capacity ? capacity * 2 : 64;
    Entry *grown = realloc(entries, more * sizeof *grown);
    if (!grown) abort();
    entries = grown, capacity = more;
  }
  size_t i = count;
  while (i && entries[i - 1].at > at) i--;
  memmove(entries + i + 1, entries + i, (count - i) * sizeof *entries);
  entries[i] = (Entry){task, at};
  count++;
  pthread_mutex_unlock(&lock);
}

bool tasks_take(uint64_t now, FlutterTask *task, uint64_t *next) {
  pthread_mutex_lock(&lock);
  bool due = count && entries[0].at <= now;
  *next = count && !due ? entries[0].at : 0;
  if (due) {
    *task = entries[0].task;
    memmove(entries, entries + 1, --count * sizeof *entries);
  }
  pthread_mutex_unlock(&lock);
  return due;
}
