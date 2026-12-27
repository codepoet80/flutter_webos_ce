import 'dart:io';

import 'package:flutter_webos_ce/src/config.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:test/test.dart';

void main() {
  late Directory project;
  setUp(() => project = Directory.systemTemp.createTempSync('config'));
  tearDown(() => project.deleteSync(recursive: true));

  void write(String name, String text) =>
      File('${project.path}/$name').writeAsStringSync(text);
  Matcher buildError(String part) => throwsA(
    isA<BuildError>().having((e) => e.message, 'message', contains(part)),
  );

  test('defaults from pubspec', () {
    write('pubspec.yaml', 'name: my_app\nversion: 2.1.0+7\n');
    final config = ProjectConfig.load(project);
    expect(config.id, 'com.example.my-app');
    expect(config.version, '2.1.0');
    expect(config.title, 'my_app');
    expect(config.packageName, 'my_app');
    expect(config.vendor, 'Unknown');
    expect(config.requiredMemory, 192);
    expect(config.icon, isNull);
    expect(config.splashIcon, isNull);
  });

  test('yaml overrides', () {
    write('pubspec.yaml', 'name: my_app\n');
    write('icon.png', 'x');
    write(
      'flutter_webos_ce.yaml',
      'id: org.example.player\ntitle: Player\nversion: 3.0.1\nvendor: Me\nicon: icon.png\nrequired_memory: 256\n',
    );
    final config = ProjectConfig.load(project);
    expect(
      [config.id, config.title, config.version, config.vendor],
      ['org.example.player', 'Player', '3.0.1', 'Me'],
    );
    expect(config.requiredMemory, 256);
    expect(config.icon!.existsSync(), isTrue);
  });

  test('a pre-release version is cut to three numbers', () {
    write('pubspec.yaml', 'name: a\nversion: 1.2.3-beta.1\n');
    expect(ProjectConfig.load(project).version, '1.2.3');
  });

  test("the pubspec's build number is kept", () {
    final root = Directory.systemTemp.createTempSync('config');
    addTearDown(() => root.deleteSync(recursive: true));
    File pubspec(String version) =>
        File('${root.path}/pubspec.yaml')
          ..writeAsStringSync('name: app\nversion: $version\n');
    pubspec('1.2.3+45');
    expect(ProjectConfig.load(root).buildNumber, '45');
    pubspec('1.2.3-beta.1');
    expect(ProjectConfig.load(root).buildNumber, '');
  });

  test('accounts are asked for', () {
    final root = Directory.systemTemp.createTempSync('config');
    addTearDown(() => root.deleteSync(recursive: true));
    File('${root.path}/pubspec.yaml').writeAsStringSync('name: app\n');
    expect(ProjectConfig.load(root).accounts, isFalse);
    final yaml = File('${root.path}/flutter_webos_ce.yaml')
      ..writeAsStringSync('accounts: true\n');
    expect(ProjectConfig.load(root).accounts, isTrue);
    yaml.writeAsStringSync('accounts: yes please\n');
    expect(() => ProjectConfig.load(root), throwsA(isA<BuildError>()));
  });

  test('bad id is named', () {
    write('pubspec.yaml', 'name: a\n');
    write('flutter_webos_ce.yaml', 'id: Not_An_Id\n');
    expect(() => ProjectConfig.load(project), buildError('Not_An_Id'));
  });

  test('a missing icon is named', () {
    write('pubspec.yaml', 'name: a\n');
    write('flutter_webos_ce.yaml', 'icon: nope.png\n');
    expect(() => ProjectConfig.load(project), buildError('nope.png'));
  });

  test('a launch image is found, and a missing one named', () {
    write('pubspec.yaml', 'name: a\n');
    write('splash.png', 'x');
    write('flutter_webos_ce.yaml', 'splash_icon: splash.png\n');
    expect(ProjectConfig.load(project).splashIcon!.existsSync(), isTrue);
    write('flutter_webos_ce.yaml', 'splash_icon: nope.png\n');
    expect(() => ProjectConfig.load(project), buildError('nope.png'));
  });

  test('packages whose native code is skipped', () {
    write('pubspec.yaml', 'name: a\n');
    expect(ProjectConfig.load(project).skipNative, isEmpty);
    write('flutter_webos_ce.yaml', 'skip_native: [flutter_soloud]\n');
    expect(ProjectConfig.load(project).skipNative, {'flutter_soloud'});
    write('flutter_webos_ce.yaml', 'skip_native: flutter_soloud\n');
    expect(() => ProjectConfig.load(project), buildError('skip_native'));
  });

  test('no pubspec', () {
    expect(() => ProjectConfig.load(project), buildError('pubspec.yaml'));
  });

  test('notifications are asked for', () {
    final root = Directory.systemTemp.createTempSync('config');
    addTearDown(() => root.deleteSync(recursive: true));
    File('${root.path}/pubspec.yaml').writeAsStringSync('name: app\n');
    expect(ProjectConfig.load(root).notifications, isFalse);
    File(
      '${root.path}/flutter_webos_ce.yaml',
    ).writeAsStringSync('notifications: true\n');
    expect(ProjectConfig.load(root).notifications, isTrue);
  });
}
