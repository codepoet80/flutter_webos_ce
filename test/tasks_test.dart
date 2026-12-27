import 'dart:io';

import 'package:test/test.dart';

/// The engine's platform tasks, compiled for this computer.
void main() {
  test('platform tasks run by time, then as posted, however many', () async {
    final work = Directory.systemTemp.createTempSync('tasks');
    addTearDown(() => work.deleteSync(recursive: true));
    File('${work.path}/test.c').writeAsStringSync(r'''
#include <assert.h>
#include <stdio.h>
#include "tasks.h"

static void post(uint64_t id, uint64_t at) {
  FlutterTask task = {.task = id};
  tasks_add(task, at);
}

int main(void) {
  FlutterTask task;
  uint64_t due;
  for (int i = 0; i < 1000; i++) post(i, 10);
  post(5000, 5);
  post(9000, 50);
  assert(tasks_take(20, &task, &due) && task.task == 5000);
  for (int i = 0; i < 1000; i++) assert(tasks_take(20, &task, &due) && task.task == (uint64_t)i);
  assert(!tasks_take(20, &task, &due) && due == 50);
  assert(tasks_take(50, &task, &due) && task.task == 9000);
  assert(!tasks_take(60, &task, &due) && due == 0);
  puts("ok");
  return 0;
}
''');
    final compiled = await Process.run('cc', [
      '-Inative/host',
      '-Inative/vendor/flutter',
      '${work.path}/test.c',
      'native/host/tasks.c',
      '-o',
      '${work.path}/test',
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
    final ran = await Process.run('${work.path}/test', []);
    expect(ran.stdout, 'ok\n', reason: '${ran.stderr}');
  });
}
