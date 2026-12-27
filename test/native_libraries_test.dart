import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webos_ce/src/downloads.dart';
import 'package:flutter_webos_ce/src/elf.dart';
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

  test('packages that would download are told to build from source', () async {
    Future<File> source() async => File('${root.path}/sqlite3.c');
    expect(await hookSettings({'sqlite3', 'flutter_soloud', 'other'}, source), {
      'sqlite3': {
        'source': 'source',
        'path': '${root.path}/sqlite3.c',
        'additional_flags': ['-Wl,--undefined-version'],
      },
      'flutter_soloud': {'no_xiph_libs': true},
    });
    expect(await hookSettings({'other'}, source), isEmpty);
  });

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
    'a package of C++17 builds, with its standard library inside',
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
    language: Language.cpp,
    std: 'c++17',
    sources: ['src/answer.cpp'],
    flags: ['-Wl,--no-undefined'],
  ).run(input: input, output: output);
});
''');
      write('src/answer.cpp', '''
#include <math.h>
#include <cmath>
#include <optional>
#include <shared_mutex>
#include <string>
#include <thread>
#include <vector>
extern "C" int answer(int x) {
  static std::shared_mutex lock;
  std::shared_lock<std::shared_mutex> held(lock);
  std::vector<std::string> words{"a", std::to_string(x)};
  std::optional<int> got;
  std::thread([&] { got = static_cast<int>(words[1].size()); }).join();
  return std::isnan(1.0) || isinf(1.0) ? 0 : got.value_or(0);
}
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
      final library = latin1.decode(libraries.values.single.readAsBytesSync());
      // The device has no C++ library to go with it.
      expect(library, isNot(contains('libstdc++.so')));
      final bytes = libraries.values.single.readAsBytesSync();
      expect(reorderRelPlt(bytes), bytes, reason: 'table order');
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 8)),
  );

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
    flags: ['-Wl,--no-undefined'],
    libraries: ['m'],
  ).run(input: input, output: output);
});
''');
      write('src/answer.c', '''
#include <dlfcn.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
static void *run(void *x) { return dlopen("x.so", RTLD_NOW) ? x : 0; }
double answer(double x) {
  pthread_t t;
  pthread_create(&t, 0, run, 0);
  printf("asked");
  return sqrt(x) * 42;
}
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
      expect(reorderRelPlt(header), header, reason: 'table order');
      final flags = ByteData.sublistView(header).getUint32(36, Endian.little);
      expect(flags & 0x400, 0x400, reason: 'hard float');
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 8)),
  );

  group(
    'choosing what gets built',
    () {
      void write(String path, String text) => File('${root.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);

      // A package whose script compiles the file its settings name, as sqlite3's
      // does, or its own when there are none.
      Future<Directory> app({String settings = ''}) async {
        write('app/pubspec.yaml', '''
name: app
environment:
  sdk: ^3.10.0
dependencies:
  sqlite3:
    path: ../sqlite3
  broken:
    path: ../broken
  also_broken:
    path: ../also_broken
$settings''');
        for (final (name, script) in [
          (
            'sqlite3',
            r'''
  final path = input.userDefines.path('path');
  await CBuilder.library(
    name: 'sqlite3',
    assetName: 'sqlite3.dart',
    sources: [path?.toFilePath() ?? 'src/own.c'],
    // Like sqlite3's script, exports a list of names, one of which this
    // source does not have.
    flags: [
      '-Wl,--version-script=${input.packageRoot.toFilePath()}src/names.map',
      ...?(input.userDefines['additional_flags'] as List?)?.cast<String>(),
      if (path == null) '-Wl,--undefined-version',
    ],
  ).run(input: input, output: output);
''',
          ),
          ('broken', "  throw StateError('cannot build this');\n"),
          ('also_broken', "  throw StateError('nor this');\n"),
        ]) {
          write('$name/pubspec.yaml', '''
name: $name
environment:
  sdk: ^3.10.0
dependencies:
  code_assets: any
  hooks: any
  native_toolchain_c: any
''');
          write('$name/hook/build.dart', '''
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) => build(args, (input, output) async {
$script});
''');
        }
        write(
          'sqlite3/src/own.c',
          'int from_the_package(void) { return 1; }\n',
        );
        write(
          'sqlite3/src/names.map',
          '{ global: from_the_package; from_the_tool; newer_name; local: *; };\n',
        );
        write('given/sqlite3.c', 'int from_the_tool(void) { return 2; }\n');
        final dart = await FlutterSdk.locate();
        final got = await Process.run(dart.dart.path, [
          'pub',
          'get',
          '--offline',
        ], workingDirectory: '${root.path}/app');
        expect(got.exitCode, 0, reason: '${got.stderr}');
        return Directory('${root.path}/app');
      }

      Future<String> sqlite(Directory project) async {
        final cache = Cache(
          defaultCacheRoot(Platform.environment),
          confirm: (_) => false,
        );
        final libraries = await buildNativeLibraries(
          project,
          dart: (await FlutterSdk.locate()).dart,
          sysroot: await assembleSysroot(cache),
          ndk: findNdk(Platform.environment)!,
          work: Directory('${project.path}/build/webos/intermediates'),
          skip: {'broken', 'also_broken'},
          sqliteSource: () async => File('${root.path}/given/sqlite3.c'),
        );
        return latin1.decode(libraries.values.single.readAsBytesSync());
      }

      test('sqlite3 is compiled from the source the tool supplies', () async {
        expect(await sqlite(await app()), contains('from_the_tool'));
      });

      test("an app's own build settings are left alone", () async {
        final project = await app(
          settings: '''
hooks:
  user_defines:
    sqlite3:
      note: mine
''',
        );
        expect(await sqlite(project), contains('from_the_package'));
      });
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
