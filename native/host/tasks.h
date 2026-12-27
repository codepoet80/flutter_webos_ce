// The engine's platform tasks, waiting for their time.
#include <stdbool.h>
#include "embedder.h"

// Takes [task] to run at [at], in the engine's nanoseconds. Safe from any thread.
void tasks_add(FlutterTask task, uint64_t at);

// The task that is due at [now]: the earliest, and of equals the first added.
// With none due, [next] is when the first one will be, or 0 with none waiting.
bool tasks_take(uint64_t now, FlutterTask *task, uint64_t *next);
