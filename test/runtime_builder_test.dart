@Tags(['slow'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webos_ce/src/downloads.dart';
import 'package:flutter_webos_ce/src/elf.dart';
import 'package:flutter_webos_ce/src/ndk.dart';
import 'package:flutter_webos_ce/src/runtime_builder.dart';
import 'package:test/test.dart';

void main() {
  final cacheRoot = defaultCacheRoot(Platform.environment);
  final ndk = findNdk(Platform.environment);
  final ready =
      ndk != null && Directory('${cacheRoot.path}/downloads').existsSync();

  test(
    'programs the TouchPad can load',
    () async {
      final runtime = await buildRuntime(
        cache: Cache(cacheRoot, confirm: (_) => false),
        engineRevision: engineRevision,
        ndk: ndk!,
      );
      String versions(String file) =>
          Process.runSync(llvmTool(ndk, 'llvm-readelf'), [
                '-V',
                '${runtime.path}/$file',
              ]).stdout
              as String;
      int newest(String file) => [
        for (final m in RegExp(r'GLIBC_2\.(\d+)').allMatches(versions(file)))
          int.parse(m[1]!),
      ].fold(0, (a, b) => a > b ? a : b);

      for (final file in [
        'launcher',
        'flutter_host',
        'host_sw',
        'lib/ld',
        'lib/ld-linux-armhf.so.3',
        'lib/libc.so.6',
        'lib/libm.so.6',
        'lib/libdl.so.2',
        'lib/libpthread.so.0',
        'lib/librt.so.1',
        // Without these no host name resolves.
        'lib/libnss_dns.so.2',
        'lib/libresolv.so.2',
        'lib/libjack.so.0',
        'lib/libflutter_engine.so',
      ]) {
        expect(
          File('${runtime.path}/$file').existsSync(),
          isTrue,
          reason: file,
        );
      }
      expect(newest('launcher'), 4);
      for (final file in [
        'flutter_host',
        'host_sw',
        'lib/libflutter_engine.so',
      ]) {
        expect(newest(file), lessThanOrEqualTo(19), reason: file);
      }
      for (final file in [
        'launcher',
        'flutter_host',
        'host_sw',
        'lib/libjack.so.0',
        'lib/libflutter_engine.so',
      ]) {
        final Uint8List bytes = File('${runtime.path}/$file').readAsBytesSync();
        expect(reorderRelPlt(bytes), bytes, reason: '$file table order');
        if (!file.startsWith('lib/')) {
          final text = latin1.decode(bytes);
          expect(text, isNot(contains('speed:')), reason: file);
          expect(text, isNot(contains('tone.mp3')), reason: file);
        }
      }
      final needed = Process.runSync(llvmTool(ndk, 'llvm-readelf'), [
        '-d',
        '${runtime.path}/launcher',
      ]).stdout;
      expect(needed, contains('[libdl.so.2]'));
    },
    skip: ready ? false : 'needs the NDK and the cached downloads',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
