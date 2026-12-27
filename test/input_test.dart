import 'dart:io';

import 'package:test/test.dart';

void main() {
  test(
    'the program is told when the app leaves the front and comes back',
    () async {
      final work = Directory.systemTemp.createTempSync('input');
      addTearDown(() => work.deleteSync(recursive: true));
      File('${work.path}/test.c').writeAsStringSync(r'''
#include <stdint.h>
#include <stdio.h>
#include "launcher.h"
#include "sdl.h"

// Losing only the pointer, then losing and regaining the app's card.
static const uint8_t events[][3] = {{1, 0, 1}, {1, 0, 6}, {1, 1, 6}};
int SDL_PollEvent(SDL_Event *e) {
  static int next;
  if (next == 3) return 0;
  e->active.type = events[next][0], e->active.gain = events[next][1], e->active.state = events[next][2];
  return ++next;
}
int io_all(int fd, void *data, size_t length, int writing) {
  uint32_t *m = data;
  printf("%u %u %u\n", m[0], m[1], m[2]);
  return 0;
}
void say(const char *format, ...) {}
int main(void) { return input_poll(3); }
''');
      final compiled = await Process.run('cc', [
        '-Inative/launcher',
        '${work.path}/test.c',
        'native/launcher/input.c',
        '-o',
        '${work.path}/test',
      ]);
      expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
      final ran = await Process.run('${work.path}/test', []);
      expect(ran.stdout, '23 0 0\n23 1 0\n');
    },
  );
}
