import 'package:test/test.dart';

import 'c_program.dart';

void main() {
  test('the app is known to Flutter by its ID, not its program', () async {
    final out = await runC(
      r'''
#include <stdio.h>
#include <stdlib.h>

void *g_application_get_default(void);
const char *g_application_get_application_id(void *application);

int main(void) {
  unsetenv("FLUTTER_WEBOS_APP_ID");
  printf("%d;", g_application_get_default() != NULL);
  setenv("FLUTTER_WEBOS_APP_ID", "com.example.app", 1);
  void *application = g_application_get_default();
  printf("%s", g_application_get_application_id(application));
  return 0;
}
''',
      ['native/host/gio.c'],
      'native/host',
    );
    expect(out, '0;com.example.app');
  });
}
