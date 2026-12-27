import 'dart:convert';
import 'dart:io';

import 'package:flutter_webos_ce/src/plugins.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('plugins'));
  tearDown(() => root.deleteSync(recursive: true));

  File write(String path, String text) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  File packageConfig(List<String> names) => write(
    '.dart_tool/package_config.json',
    jsonEncode({
      'configVersion': 2,
      'packages': [
        for (final name in names) {'name': name, 'rootUri': '../$name'},
      ],
    }),
  );

  test('packages with a Dart class for webOS are found', () {
    write('links_webos/pubspec.yaml', '''
name: links_webos
flutter:
  plugin:
    implements: links
    platforms:
      webos:
        dartPluginClass: LinksWebOS
''');
    write('sound/pubspec.yaml', '''
name: sound
flutter:
  plugin:
    platforms:
      webos:
        dartPluginClass: SoundWebOS
        dartFileName: src/webos.dart
      linux:
        pluginClass: SoundPlugin
''');
    write('plain/pubspec.yaml', 'name: plain\n');
    final found = webosPlugins(
      packageConfig(['sound', 'plain', 'links_webos', 'gone']),
    );
    expect(
      [for (final p in found) (p.name, p.dartClass, p.file, p.implements)],
      [
        ('links_webos', 'LinksWebOS', 'links_webos.dart', 'links'),
        ('sound', 'SoundWebOS', 'src/webos.dart', 'sound'),
      ],
    );
  });

  const plugin = WebOSPlugin(
    name: 'links_webos',
    dartClass: 'LinksWebOS',
    file: 'links_webos.dart',
    implements: 'links',
  );

  test("webOS classes are registered after Flutter's", () {
    const flutters = '''
import 'dart:io';

@pragma('vm:entry-point')
class _PluginRegistrant {

  @pragma('vm:entry-point')
  static void register() {
    if (Platform.isLinux) {}
  }
}
''';
    final source = webosRegistrant(flutters, [plugin]);
    expect(
      source,
      contains(
        "import 'package:links_webos/links_webos.dart' as webos_links_webos;\n",
      ),
    );
    expect(source.indexOf('import '), lessThan(source.indexOf('@pragma')));
    final register = source.substring(
      source.indexOf('static void register() {'),
      source.indexOf('static void _flutterRegister() {'),
    );
    expect(
      register.indexOf('_flutterRegister();'),
      lessThan(
        register.indexOf('webos_links_webos.LinksWebOS.registerWith();'),
      ),
    );
    expect(source, contains('if (Platform.isLinux) {}'));
  });

  test('an app with no other plugins still registers them', () {
    final source = webosRegistrant(null, [plugin]);
    expect(
      source,
      contains("@pragma('vm:entry-point')\nclass _PluginRegistrant"),
    );
    expect(source, contains('webos_links_webos.LinksWebOS.registerWith();'));
  });
}
