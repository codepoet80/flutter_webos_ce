import 'dart:io';

import 'package:flutter_webos_ce/src/cmake_plugins.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('cmake'));
  tearDown(() => root.deleteSync(recursive: true));

  String add(String path) =>
      (File('${root.path}/$path')..createSync(recursive: true)).path;

  test('CMake on the path comes first', () {
    final onPath = add('bin/cmake');
    add('sdk/cmake/3.22.1/bin/cmake');
    final found = findCmake({
      'PATH': '${root.path}/none:${root.path}/bin',
      'ANDROID_HOME': '${root.path}/sdk',
    });
    expect(found?.path, onPath);
  });

  test("else the newest of the Android SDK's", () {
    add('sdk/cmake/3.9.0/bin/cmake');
    final newest = add('sdk/cmake/3.22.1/bin/cmake');
    final found = findCmake({'PATH': '', 'ANDROID_HOME': '${root.path}/sdk'});
    expect(found?.path, newest);
    expect(findCmake({'PATH': ''}), isNull);
  });
}
