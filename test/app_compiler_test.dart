import 'dart:convert';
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

  test('a workspace member uses the package config above it', () {
    final config = write('.dart_tool/package_config.json', '{}');
    final member = Directory('${root.path}/packages/app')
      ..createSync(recursive: true);
    expect(
      findPackageConfig(member).resolveSymbolicLinksSync(),
      config.resolveSymbolicLinksSync(),
    );
  });

  test('plugins with native Linux code are listed, FFI ones apart', () {
    for (final (name, linux) in [
      ('audio', 'pluginClass: AudioPlugin'),
      ('sums', 'ffiPlugin: true'),
      ('both', 'ffiPlugin: true\n        pluginClass: BothPlugin'),
    ]) {
      write('$name/pubspec.yaml', '''
name: $name
flutter:
  plugin:
    platforms:
      linux:
        $linux
''');
    }
    String entry(String name, {bool native = true}) =>
        '{"name":"$name","path":"${root.path}/$name/","native_build":$native}';
    write('.flutter-plugins-dependencies', '''
{"plugins":{"linux":[${entry('audio')},${entry('sums')},${entry('both')},
${entry('dart_only', native: false)}],"android":[${entry('other')}]}}''');
    final plugins = nativePluginsOf(root);
    expect(
      [for (final plugin in plugins) (plugin.name, plugin.ffi)],
      [('audio', false), ('sums', true), ('both', false)],
    );
    expect(plugins[1].path.path, '${root.path}/sums/');
    expect(nativePluginsOf(Directory('${root.path}/none')), isEmpty);
  });

  test('the plugin registrant is compiled in when Flutter made one', () {
    expect(registrantArguments(root), isEmpty);
    final file = write(
      '.dart_tool/flutter_build/dart_plugin_registrant.dart',
      '',
    );
    final uri = file.absolute.uri.toString();
    expect(registrantArguments(root), [
      '--source',
      uri,
      '--source',
      'package:flutter/src/dart_plugin_registrant.dart',
      '-Dflutter.dart_plugin_registrant=$uri',
    ]);
  });

  test('the ARM compiler is not fetched without a yes', () async {
    final sdk = FlutterSdk(
      root: root,
      engineRevision: engineRevision,
      dartVersion: '3.0.0',
    );
    final asked = <Download>[];
    await expectLater(
      genSnapshot(
        sdk,
        root,
        home: root.path,
        confirm: (missing) {
          asked.addAll(missing);
          return false;
        },
      ),
      throwsA(
        isA<BuildError>().having(
          (e) => e.message,
          'message',
          contains('--yes'),
        ),
      ),
    );
    expect(asked.single.name, contains('gen_snapshot'));
  });

  test(
    'the app can tell at compile time that it is built for webOS',
    () async {
      final project = '${root.path}/flagged';
      final created = await Process.run('flutter', [
        'create',
        '--platforms',
        'linux',
        project,
      ]);
      expect(created.exitCode, 0, reason: '${created.stderr}');
      File('$project/lib/main.dart').writeAsStringSync('''
void main() => print(
  const bool.fromEnvironment('FLUTTER_WEBOS') ? 'built-for-webos' : 'elsewhere',
);
''');
      final app = await compileApp(
        await FlutterSdk.locate(),
        Directory(project),
        confirm: (_) => false,
      );
      expect(
        latin1.decode(app.aot!.readAsBytesSync()),
        contains('built-for-webos'),
      );
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 8)),
  );

  test(
    "a Dart plugin's Linux implementation reaches the program",
    () async {
      final project = '${root.path}/plugged';
      for (final (arguments, folder) in [
        (['create', '--platforms', 'linux', project], null),
        (['pub', 'add', 'path_provider'], project),
      ]) {
        final result = await Process.run(
          'flutter',
          arguments,
          workingDirectory: folder,
        );
        expect(result.exitCode, 0, reason: '${result.stderr}');
      }
      File('$project/lib/main.dart').writeAsStringSync('''
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  print(await getTemporaryDirectory());
}
''');
      final app = await compileApp(
        await FlutterSdk.locate(),
        Directory(project),
        confirm: (_) => false,
      );
      expect(
        latin1.decode(app.aot!.readAsBytesSync()),
        contains('PathProviderLinux'),
      );
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 8)),
  );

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
        confirm: (_) => false,
      );
      final header = app.aot!.readAsBytesSync().sublist(0, 20);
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
