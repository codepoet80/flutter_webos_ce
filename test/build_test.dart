@Tags(['slow'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_webos_ce/src/build.dart';
import 'package:test/test.dart';

import 'native_app.dart';

/// The files an .ipk installs.
Archive dataOf(File ipk) {
  final bytes = ipk.readAsBytesSync();
  var at = 8;
  while (at < bytes.length) {
    final name = ascii.decode(bytes.sublist(at, at + 16)).trim();
    final size = int.parse(
      ascii.decode(bytes.sublist(at + 48, at + 58)).trim(),
    );
    if (name == 'data.tar.gz') {
      return TarDecoder().decodeBytes(
        GZipDecoder().decodeBytes(bytes.sublist(at + 60, at + 60 + size)),
      );
    }
    at += 60 + size + size % 2;
  }
  throw StateError('No data.tar.gz in $ipk');
}

void main() {
  test('a new Flutter app becomes an installable package', () async {
    final root = Directory.systemTemp.createTempSync('build');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = '${root.path}/counter_app';
    final created = await Process.run('flutter', [
      'create',
      '--platforms',
      'linux',
      project,
    ]);
    expect(created.exitCode, 0, reason: '${created.stderr}');

    final ipk = await build(
      Directory(project),
      output: Directory('${root.path}/out'),
      assumeYes: false,
    );
    expect(
      ipk.uri.pathSegments.last,
      'com.example.counter-app_1.0.0_armv7.ipk',
    );

    final data = dataOf(ipk);
    const app = './usr/palm/applications/com.example.counter-app';
    for (final file in [
      'launcher',
      'flutter_host',
      'host_sw',
      'app.so',
      'icudtl.dat',
      'icon.png',
      'NOTICES.txt',
      'appinfo.json',
      'lib/ld',
      'lib/libflutter_engine.so',
      'flutter_assets/AssetManifest.bin',
    ]) {
      expect(data.findFile('$app/$file'), isNotNull, reason: file);
    }
    expect(
      data.findFile('$app/flutter_assets/fonts/Roboto-Regular.ttf'),
      isNotNull,
    );
    final notices = utf8.decode(
      data.findFile('$app/NOTICES.txt')!.readBytes()!,
    );
    for (final part in [
      'GNU LESSER GENERAL PUBLIC LICENSE',
      'Version 2.1, February 1999',
      'This is the Debian prepackaged version of the GNU C Library',
      'Apache License',
      'END OF TERMS AND CONDITIONS',
    ]) {
      expect(notices, contains(part));
    }
    expect(data.findFile('$app/lib/ld')!.mode & 0x49, isNot(0));
    final icon = data.findFile('$app/icon.png')!.readBytes()!;
    expect(icon.sublist(1, 4), ascii.encode('PNG'));
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('a debug build carries the code for the engine to compile', () async {
    final root = Directory.systemTemp.createTempSync('build');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = '${root.path}/debug_app';
    await Process.run('flutter', ['create', '--platforms', 'linux', project]);
    final ipk = await build(
      Directory(project),
      output: Directory('${root.path}/out'),
      assumeYes: true,
      debug: true,
    );
    final data = dataOf(ipk);
    const app = './usr/palm/applications/com.example.debug-app';
    expect(data.findFile('$app/app.so'), isNull);
    expect(data.findFile('$app/flutter_assets/kernel_blob.bin'), isNotNull);
    expect(data.findFile('$app/lib/libflutter_engine.so'), isNotNull);
  }, timeout: const Timeout(Duration(minutes: 8)));

  test("an FFI plugin's CMake libraries are packaged", () async {
    final root = Directory.systemTemp.createTempSync('build');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = Directory('${root.path}/ffi_app');
    await createFfiPluginApp(project.path);
    final ipk = await build(
      project,
      output: Directory('${root.path}/out'),
      assumeYes: false,
    );
    const app = './usr/palm/applications/com.example.ffi-app';
    final library = dataOf(ipk).findFile('$app/lib/libsum_plugin.so');
    expect(library, isNotNull);
    final header = library!.readBytes()!.sublist(0, 20);
    expect(header.sublist(1, 4), ascii.encode('ELF'));
    expect(header[18], 40, reason: 'built for ARM');
  }, timeout: const Timeout(Duration(minutes: 8)));

  test("a package's webOS class is registered in the build", () async {
    final root = Directory.systemTemp.createTempSync('build');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = '${root.path}/links_app';
    await Process.run('flutter', ['create', '--platforms', 'linux', project]);
    final added = await Process.run('flutter', [
      'pub',
      'add',
      'url_launcher',
      'url_launcher_webos:{"path":"${Directory.current.path}/packages/url_launcher_webos"}',
    ], workingDirectory: project);
    expect(added.exitCode, 0, reason: '${added.stderr}');
    await build(
      Directory(project),
      output: Directory('${root.path}/out'),
      assumeYes: false,
    );
    final registrant = File(
      '$project/build/webos/intermediates/webos_plugin_registrant.dart',
    ).readAsStringSync();
    expect(registrant, contains('UrlLauncherWebOS.registerWith();'));
  }, timeout: const Timeout(Duration(minutes: 8)));

  test("an app's native code is packaged and named to the engine", () async {
    final root = Directory.systemTemp.createTempSync('build');
    addTearDown(() => root.deleteSync(recursive: true));
    final project = Directory('${root.path}/native_app');
    await createNativeApp(project.path);
    final ipk = await build(
      project,
      output: Directory('${root.path}/out'),
      assumeYes: false,
    );
    final data = dataOf(ipk);
    const app = './usr/palm/applications/com.example.native-app';
    expect(data.findFile('$app/lib/libanswer.so'), isNotNull);
    final manifest = utf8.decode(
      data
          .findFile('$app/flutter_assets/NativeAssetsManifest.json')!
          .readBytes()!,
    );
    expect(manifest, contains('"linux_arm"'));
    expect(
      data.files.where((f) => f.name.contains('native_assets/jniLibs')),
      isEmpty,
    );
  }, timeout: const Timeout(Duration(minutes: 8)));
}
