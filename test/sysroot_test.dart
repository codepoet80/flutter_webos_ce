import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:flutter_webos_ce/src/sysroot.dart';
import 'package:test/test.dart';

Uint8List deb(List<ArchiveFile> files) {
  final archive = Archive();
  files.forEach(archive.add);
  final data = XZEncoder().encodeBytes(TarEncoder().encodeBytes(archive));
  return _ar({'debian-binary': utf8.encode('2.0\n'), 'data.tar.xz': data});
}

Uint8List _ar(Map<String, List<int>> members) {
  final out = BytesBuilder()..add(ascii.encode('!<arch>\n'));
  for (final MapEntry(:key, :value) in members.entries) {
    out.add(
      ascii.encode(
        '${key.padRight(16)}${'0'.padRight(12)}'
        '${'0'.padRight(6)}${'0'.padRight(6)}${'100644'.padRight(8)}'
        '${'${value.length}'.padRight(10)}`\n',
      ),
    );
    out.add(value);
    if (value.length.isOdd) out.addByte(10);
  }
  return out.takeBytes();
}

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('sysroot'));
  tearDown(() => root.deleteSync(recursive: true));

  test('files are unpacked and absolute links made relative', () {
    unpackDeb(
      deb([
        ArchiveFile.string('./lib/arm/libc.so', 'c'),
        ArchiveFile.symlink('./usr/lib/arm/libc.so', '/lib/arm/libc.so'),
      ]),
      root,
    );
    final link = Link('${root.path}/usr/lib/arm/libc.so');
    expect(link.targetSync(), '../../../lib/arm/libc.so');
    expect(File(link.path).readAsStringSync(), 'c');
  });

  test('a gzipped payload, as jessie uses, is unpacked too', () {
    final tar = TarEncoder().encodeBytes(
      Archive()..add(ArchiveFile.string('./lib/a', 'a')),
    );
    unpackDeb(_ar({'data.tar.gz': GZipEncoder().encodeBytes(tar)}), root);
    expect(File('${root.path}/lib/a').readAsStringSync(), 'a');
  });

  test('nothing is written outside the folder', () {
    for (final files in [
      [ArchiveFile.string('../out', 'x')],
      [ArchiveFile.symlink('./a', '../../etc')],
    ]) {
      expect(() => unpackDeb(deb(files), root), throwsA(isA<BuildError>()));
    }
  });
}
