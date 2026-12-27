// Flutter's path_provider asks GIO for the application's ID to name the folders an app keeps its
// files in, and names them after the running program where there is no GIO. That would give the
// GPU and software programs a folder each, so this answers with the ID the launcher passes on.
#include <stdlib.h>

void *g_application_get_default(void) { return getenv("FLUTTER_WEBOS_APP_ID"); }

const char *g_application_get_application_id(void *application) { return application; }
