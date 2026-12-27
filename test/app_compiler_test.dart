import 'dart:io';

import 'package:flutter_webos_ce/src/app_compiler.dart';
import 'package:flutter_webos_ce/src/downloads.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:flutter_webos_ce/src/flutter_sdk.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('compile'));
  tearDown(() => root.deleteSync(recursive: true));

  File write(String path, String text) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  test('a Flutter version without an engine names the one that has', () async {
    final sdk = FlutterSdk(
      root: root,
      engineRevision: 'abc123',
      dartVersion: '3.0.0',
    );
    await expectLater(
      compileApp(sdk, root),
      throwsA(
        isA<BuildError>().having(
          (e) => e.message,
          'message',
          allOf(contains('abc123'), contains(engineRevision)),
        ),
      ),
    );
  });

  test('a workspace member uses the package config above it', () {
    final config = write('.dart_tool/package_config.json', '{}');
    final member = Directory('${root.path}/packages/app')
      ..createSync(recursive: true);
    expect(
      findPackageConfig(member).resolveSymbolicLinksSync(),
      config.resolveSymbolicLinksSync(),
    );
  });

  test('plugins with native Linux code are listed', () {
    write('.flutter-plugins-dependencies', '''
{"plugins":{"linux":[{"name":"audio","native_build":true},{"name":"dart_only","native_build":false}],
"android":[{"name":"other","native_build":true}]}}''');
    expect(nativePluginsOf(root), ['audio']);
    expect(nativePluginsOf(Directory('${root.path}/none')), isEmpty);
  });

  test(
    'a new app in a folder with a space compiles to an ARM program',
    () async {
      final project = '${root.path}/my app';
      final created = await Process.run('flutter', [
        'create',
        '--project-name',
        'spaced',
        '--platforms',
        'linux',
        project,
      ]);
      expect(created.exitCode, 0, reason: '${created.stderr}');
      final app = await compileApp(
        await FlutterSdk.locate(),
        Directory(project),
      );
      final header = app.aot.readAsBytesSync().sublist(0, 20);
      expect(header.sublist(0, 4), [0x7f, 0x45, 0x4c, 0x46]);
      expect([header[4], header[18]], [1, 40], reason: '32-bit ARM');
      expect(File('${app.assets.path}/AssetManifest.bin').existsSync(), isTrue);
      expect(app.icudtl.existsSync(), isTrue);
      expect(app.nativePlugins, isEmpty);
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
