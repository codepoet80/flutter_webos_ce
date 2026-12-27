import 'dart:io';

import 'package:flutter_webos_ce/src/config.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:flutter_webos_ce/src/ndk.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('problems'));
  tearDown(() => root.deleteSync(recursive: true));

  Matcher buildError(String text) => throwsA(
    isA<BuildError>().having((e) => e.message, 'message', contains(text)),
  );

  void write(String path, String text) =>
      File('${root.path}/$path').writeAsStringSync(text);

  for (final key in ['title', 'vendor']) {
    test('a line break in the $key is refused', () {
      write('pubspec.yaml', 'name: a\n');
      write('flutter_webos_ce.yaml', '$key: "one\\ntwo"\n');
      expect(() => ProjectConfig.load(root), buildError(key));
    });
  }

  test('the renderer is the GPU unless the app asks for software', () {
    write('pubspec.yaml', 'name: a\n');
    expect(ProjectConfig.load(root).softwareRenderer, isFalse);
    write('flutter_webos_ce.yaml', 'renderer: software\n');
    expect(ProjectConfig.load(root).softwareRenderer, isTrue);
    write('flutter_webos_ce.yaml', 'renderer: vulkan\n');
    expect(() => ProjectConfig.load(root), buildError('renderer'));
  });

  test('a folder that is no NDK is said to be one', () {
    expect(() => checkNdk(root), buildError(root.path));
  });

  test('--help says how to use the tool, and succeeds', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/flutter_webos_ce.dart',
      '--help',
    ]);
    expect(result.exitCode, 0);
    expect(result.stdout, contains('build'));
  });
}
