import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webos_ce/src/downloads.dart';
import 'package:flutter_webos_ce/src/flutter_sdk.dart';
import 'package:flutter_webos_ce/src/ipk.dart';
import 'package:flutter_webos_ce/src/native_libraries.dart';
import 'package:flutter_webos_ce/src/ndk.dart';
import 'package:flutter_webos_ce/src/sysroot.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('native'));
  tearDown(() => root.deleteSync(recursive: true));

  test('the engine is told where each library is, for webOS', () {
    final library = File('${root.path}/libanswer.so')..writeAsStringSync('so');
    final files = <String, PackageFile>{
      // What `flutter build bundle` leaves: Android's libraries.
      'flutter_assets/native_assets/jniLibs/lib/armeabi-v7a/libanswer.so':
          PackageFile(Uint8List(1)),
      'flutter_assets/NativeAssetsManifest.json': PackageFile(Uint8List(2)),
    };
    addNativeLibraries(files, {'package:answer/answer.dart': library});
    expect(files.keys, {
      'lib/libanswer.so',
      'flutter_assets/NativeAssetsManifest.json',
    });
    expect(
      jsonDecode(
        utf8.decode(files['flutter_assets/NativeAssetsManifest.json']!.bytes),
      ),
      {
        'format-version': [1, 0, 0],
        'native-assets': {
          'linux_arm': {
            'package:answer/answer.dart': ['absolute', 'lib/libanswer.so'],
          },
        },
      },
    );
  });

  test(
    "a package's build script produces a hard-float ARM library",
    () async {
      void write(String path, String text) => File('${root.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      write('pubspec.yaml', '''
name: answer
environment:
  sdk: ^3.10.0
dependencies:
  code_assets: any
  hooks: any
  native_toolchain_c: any
''');
      write('hook/build.dart', '''
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) => build(args, (input, output) async {
  await CBuilder.library(
    name: 'answer',
    assetName: 'answer.dart',
    sources: ['src/answer.c'],
  ).run(input: input, output: output);
});
''');
      write('src/answer.c', '''
#include <math.h>
#include <stdio.h>
double answer(double x) { printf("asked"); return sqrt(x) * 42; }
''');
      final dart = await FlutterSdk.locate();
      final got = await Process.run(dart.dart.path, [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: root.path);
      expect(got.exitCode, 0, reason: '${got.stderr}');

      final cache = Cache(
        defaultCacheRoot(Platform.environment),
        confirm: (_) => false,
      );
      final libraries = await buildNativeLibraries(
        root,
        dart: dart.dart,
        sysroot: await assembleSysroot(cache),
        ndk: findNdk(Platform.environment)!,
        work: Directory('${root.path}/build/webos/intermediates'),
      );
      expect(libraries.keys, ['package:answer/answer.dart']);
      final header = libraries.values.single.readAsBytesSync();
      expect(header.sublist(1, 4), ascii.encode('ELF'));
      expect(header[18], 40, reason: 'ARM');
      final flags = ByteData.sublistView(header).getUint32(36, Endian.little);
      expect(flags & 0x400, 0x400, reason: 'hard float');
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
