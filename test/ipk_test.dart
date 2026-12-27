import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_webos_ce/src/config.dart';
import 'package:flutter_webos_ce/src/ipk.dart';
import 'package:test/test.dart';

Map<String, Uint8List> arMembers(Uint8List ar) {
  expect(ascii.decode(ar.sublist(0, 8)), '!<arch>\n');
  final members = <String, Uint8List>{};
  var at = 8;
  while (at < ar.length) {
    final name = ascii.decode(ar.sublist(at, at + 16)).trim();
    final size = int.parse(ascii.decode(ar.sublist(at + 48, at + 58)).trim());
    members[name] = ar.sublist(at + 60, at + 60 + size);
    at += 60 + size + size % 2;
  }
  return members;
}

Archive untar(Uint8List gz) =>
    TarDecoder().decodeBytes(GZipDecoder().decodeBytes(gz));

void main() {
  final config = ProjectConfig(
    id: 'com.example.app',
    title: 'My "App"',
    version: '1.2.3',
    vendor: 'Me',
    packageName: 'app',
    requiredMemory: 200,
  );
  final ipk = buildIpk(
    config: config,
    appFiles: {
      'launcher': PackageFile(Uint8List.fromList([1]), executable: true),
      'flutter_assets/a.txt': PackageFile(Uint8List.fromList([2, 3])),
      'sysfonts/a.ttf': PackageFile.link('/usr/share/fonts/a.ttf'),
    },
  );
  const app = './usr/palm/applications/com.example.app';

  test('a link is packed as a link', () {
    final data = untar(arMembers(ipk)['data.tar.gz']!);
    expect(
      data.findFile('$app/sysfonts/a.ttf')!.symbolicLink,
      '/usr/share/fonts/a.ttf',
    );
  });

  test('members in the order webOS expects', () {
    expect(arMembers(ipk).keys.toList(), [
      'debian-binary',
      'control.tar.gz',
      'data.tar.gz',
    ]);
    expect(utf8.decode(arMembers(ipk)['debian-binary']!), '2.0\n');
  });

  test('the app and package describe themselves', () {
    final data = untar(arMembers(ipk)['data.tar.gz']!);
    Map<String, Object?> json(String path) =>
        jsonDecode(utf8.decode(data.findFile(path)!.readBytes()!));
    final info = json('$app/appinfo.json');
    expect(info['title'], 'My "App"');
    expect(
      [info['id'], info['version'], info['vendor']],
      ['com.example.app', '1.2.3', 'Me'],
    );
    expect(
      [info['type'], info['main'], info['uiRevision'], info['requiredMemory']],
      ['pdk', 'launcher', 2, 200],
    );
    final package = json(
      './usr/palm/packages/com.example.app/packageinfo.json',
    );
    expect(package['app'], 'com.example.app');
    final control = untar(arMembers(ipk)['control.tar.gz']!);
    final text = utf8.decode(control.findFile('./control')!.readBytes()!);
    expect(text, contains('Package: com.example.app\n'));
    expect(text, contains('Architecture: armv7\n'));
  });

  test('a packaged launch image is named to the system', () {
    Map<String, Object?> appinfo(Map<String, PackageFile> files) {
      final ipk = buildIpk(config: config, appFiles: files);
      final data = untar(arMembers(ipk)['data.tar.gz']!);
      final bytes = data.findFile('$app/appinfo.json')!.readBytes()!;
      return jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
    }

    expect(appinfo({}).containsKey('splashicon'), isFalse);
    final image = PackageFile(Uint8List(4));
    expect(appinfo({'splashicon.png': image})['splashicon'], 'splashicon.png');
  });

  test('programs are executable and nothing extra is added', () {
    final data = untar(arMembers(ipk)['data.tar.gz']!);
    expect(data.findFile('$app/launcher')!.mode & 0x1ff, 0x1ed);
    expect(data.findFile('$app/flutter_assets/a.txt')!.mode & 0x1ff, 0x1a4);
    expect(
      data.files.map((f) => f.name),
      isNot(anyElement(anyOf(contains('PaxHeader'), contains('/._')))),
    );
    expect(
      data.files.map((f) => f.name.replaceAll(RegExp(r'/$'), '')),
      containsAll(['./usr', app, '$app/flutter_assets']),
    );
  });

  test('the app can read its build number beside its version', () {
    final ipk = buildIpk(
      config: ProjectConfig(
        id: 'com.example.app',
        title: 'My App',
        version: '1.0.0',
        buildNumber: '45',
        vendor: 'Me',
        packageName: 'app',
      ),
      appFiles: {},
    );
    final info = untar(
      arMembers(ipk)['data.tar.gz']!,
    ).findFile('./usr/palm/applications/com.example.app/appinfo.json')!;
    expect(
      (jsonDecode(utf8.decode(info.readBytes()!)) as Map)['buildNumber'],
      '45',
    );
  });

  test('notifications add a hidden app that posts banners', () {
    final ipk = buildIpk(
      config: ProjectConfig(
        id: 'com.example.app',
        title: 'My App',
        version: '1.0.0',
        vendor: 'Me',
        packageName: 'app',
        notifications: true,
      ),
      appFiles: {
        'icon.png': PackageFile(Uint8List.fromList([1, 2, 3])),
      },
    );
    final data = untar(arMembers(ipk)['data.tar.gz']!);
    const helper = './usr/palm/applications/com.example.app.notify';
    final info =
        jsonDecode(
              utf8.decode(data.findFile('$helper/appinfo.json')!.readBytes()!),
            )
            as Map;
    expect(
      [info['id'], info['type'], info['noWindow'], info['visible']],
      ['com.example.app.notify', 'web', true, false],
    );
    // Device Info lists it beside the app.
    expect(info['title'], 'My App notifications');
    final page = utf8.decode(data.findFile('$helper/index.html')!.readBytes()!);
    expect(page, contains('addBannerMessage'));
    expect(page, contains('"com.example.app"'), reason: 'a tap opens the app');
    expect(data.findFile('$helper/icon.png')!.readBytes(), [1, 2, 3]);
  });
}
