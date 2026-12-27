import 'dart:io';

import 'package:test/test.dart';

/// The launcher's calls to webOS's service bus, compiled for this computer.
void main() {
  test(
    'calls go to PDL, or to luna-send where PDL will not make them',
    () async {
      final work = Directory.systemTemp.createTempSync('bus');
      addTearDown(() => work.deleteSync(recursive: true));
      File('${work.path}/luna-send').writeAsStringSync(r'''
#!/bin/sh
echo "** a line that is not a reply"
printf '{"args":"%s %s %s %s","payload":%s}\n' "$1" "$2" "$3" "$5" "$6"
[ "$2" = 1 ] || echo '{"second":true}'
''');
      await Process.run('chmod', ['755', '${work.path}/luna-send']);
      File('${work.path}/test.c').writeAsStringSync(r'''
#include <assert.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include "bus.h"

static void reply(const char *message, size_t length) { printf("%.*s\n", (int)length, message); }

static void drain(void) {
  struct pollfd fds[BUS_FDS];
  for (int quiet = 0; quiet < 3;) {
    int n = bus_fds(fds);
    if (poll(fds, n, 200) > 0) bus_receive(reply), quiet = 0;
    else quiet++;
  }
}

static void ask(const char *message) { bus_request(message, strlen(message), reply); }

static int (*answer)(void *, void *);
static void *answered_user;
static int accepting(const char *uri, const char *payload, int (*callback)(void *, void *), void *user, int once) {
  printf("pdl %s %s %d\n", uri, payload, once);
  answer = callback, answered_user = user;
  return 0;
}
static const char *json(void *parms) { return parms; }

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  bus_start(NULL, NULL, "com.example.app", argv[1]);
  ask("7\n0\npalm://com.palm.audio/media/getVolume\n{\"a\":1}");
  drain();
  ask("8\n1\npalm://com.palm.audio/media/status\n{}");
  drain();
  ask("9\n0\n--help\n{}");
  ask("nonsense");
  bus_stop();

  bus_start(accepting, json, "com.example.app", argv[1]);
  ask("10\n0\nluna://a/b\n{}");
  answer("{\"volume\":3}", answered_user);
  drain();
  static char big[5000];
  memset(big, 'x', sizeof big - 1);
  answer(big, answered_user);
  drain();
  return 0;
}
''');
      final compiled = await Process.run('cc', [
        '-Inative/launcher',
        '${work.path}/test.c',
        'native/launcher/bus.c',
        '-o',
        '${work.path}/test',
      ]);
      expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
      final ran = await Process.run('${work.path}/test', [
        '${work.path}/luna-send',
      ]);
      expect(ran.stdout.toString().split('\n'), [
        '7',
        '{"args":"-n 1 -a palm://com.palm.audio/media/getVolume","payload":{"a":1}}',
        '8',
        '{"args":"-n 1000000 -a palm://com.palm.audio/media/status","payload":{}}',
        '8',
        '{"second":true}',
        '9',
        '{"returnValue":false,"errorText":"Not a service address."}',
        'pdl luna://a/b {} 1',
        '10',
        '{"volume":3}',
        '10',
        '{"returnValue":false,"errorText":"The reply is too long."}',
        '',
      ], reason: '${ran.stderr}');
    },
  );
}
