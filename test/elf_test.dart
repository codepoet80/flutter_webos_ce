import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webos_ce/src/elf.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:test/test.dart';

const base = 0x10000;

/// .rel.dyn, then 8 bytes of unwind table, then .rel.plt, as lld lays them out.
Uint8List elf({int exidxSecond = 0x7fffff00}) {
  final d = Uint8List(0x100);
  final v = ByteData.sublistView(d);
  void word(int at, int value) => v.setUint32(at, value, Endian.little);
  d.setAll(0, [0x7f, 0x45, 0x4c, 0x46, 1, 1, 1]);
  word(28, 52);
  v.setUint16(44, 2, Endian.little);
  for (final (i, header) in [
    [2, 0xa0, base + 0xa0, base + 0xa0, 40],
    [0x70000001, 0x88, base + 0x88, base + 0x88, 8],
  ].indexed) {
    for (var j = 0; j < header.length; j++) {
      word(52 + 32 * i + 4 * j, header[j]);
    }
  }
  d.fillRange(0x80, 0x88, 0x11);
  word(0x88, 0x7fffff80);
  word(0x8c, exidxSecond);
  d.fillRange(0x90, 0x98, 0x22);
  for (final (i, entry) in [
    [17, base + 0x80],
    [18, 8],
    [23, base + 0x90],
    [2, 8],
    [0, 0],
  ].indexed) {
    word(0xa0 + 8 * i, entry[0]);
    word(0xa4 + 8 * i, entry[1]);
  }
  return d;
}

int at(Uint8List d, int offset) =>
    ByteData.sublistView(d).getUint32(offset, Endian.little);

void main() {
  test(
    'swaps the tables and keeps the unwind offsets pointing where they did',
    () {
      final d = reorderRelPlt(elf());
      expect(d.sublist(0x88, 0x90), List.filled(8, 0x22));
      expect(
        at(d, 0xa0 + 8 * 2 + 4),
        base + 0x88,
        reason: 'DT_JMPREL follows .rel.dyn',
      );
      expect(at(d, 0x90), 0x7fffff78);
      expect(at(d, 0x94), 0x7ffffef8);
      expect(at(d, 52 + 32 + 4), 0x90, reason: 'PT_ARM_EXIDX moved');
      expect(at(d, 52 + 32 + 8), base + 0x90);
    },
  );

  test('cannot-unwind and inline entries keep their second word', () {
    expect(at(reorderRelPlt(elf(exidxSecond: 1)), 0x94), 1);
    expect(at(reorderRelPlt(elf(exidxSecond: 0x80b0b0b0)), 0x94), 0x80b0b0b0);
  });

  test('a second run changes nothing', () {
    final once = reorderRelPlt(elf());
    expect(reorderRelPlt(once), once);
  });

  test('a file that is not an ELF, or has another layout, is refused', () {
    expect(() => reorderRelPlt(Uint8List(100)), throwsA(isA<BuildError>()));
    final other = elf();
    ByteData.sublistView(other).setUint32(52 + 32 + 16, 4, Endian.little);
    expect(() => reorderRelPlt(other), throwsA(isA<BuildError>()));
  });

  // A folder holding an engine and the Python script that first did the reordering.
  final spike = Platform.environment['FLUTTER_WEBOS_CE_SPIKE'] ?? '';
  test(
    'matches the spike script on the real engine',
    () async {
      final out = File(
        '${Directory.systemTemp.createTempSync('elf').path}/engine',
      );
      final run = await Process.run('python3', [
        '-I',
        '$spike/fix_relplt.py',
        '$spike/engine/libflutter_engine.so',
        out.path,
      ]);
      expect(run.exitCode, 0, reason: '${run.stderr}');
      final ours = reorderRelPlt(
        File('$spike/engine/libflutter_engine.so').readAsBytesSync(),
      );
      expect(ours, out.readAsBytesSync());
      out.parent.deleteSync(recursive: true);
    },
    skip: File('$spike/fix_relplt.py').existsSync()
        ? false
        : 'FLUTTER_WEBOS_CE_SPIKE is not set',
  );
}
