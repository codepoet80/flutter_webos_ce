import 'dart:io';

/// Compiles [main] with [sources] for this computer and returns what it prints.
Future<String> runC(String main, List<String> sources, String include) async {
  final work = Directory.systemTemp.createTempSync('c');
  try {
    File('${work.path}/test.c').writeAsStringSync(main);
    final compiled = await Process.run('cc', [
      '-Wall',
      '-Werror',
      '-I$include',
      '${work.path}/test.c',
      ...sources,
      '-o',
      '${work.path}/test',
    ]);
    if (compiled.exitCode != 0) throw StateError('${compiled.stderr}');
    final ran = await Process.run('${work.path}/test', []);
    if (ran.exitCode != 0) throw StateError('exit ${ran.exitCode}');
    return ran.stdout as String;
  } finally {
    work.deleteSync(recursive: true);
  }
}
