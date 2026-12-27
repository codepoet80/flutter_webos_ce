import 'dart:typed_data';

import 'errors.dart';

/// Makes `.rel.plt` start where `.rel.dyn` ends, which loaders up to glibc 2.19
/// assume. lld puts `.ARM.exidx` between them on ARM, so the two are swapped and
/// the unwind table's place-relative offsets adjusted for its move.
Uint8List reorderRelPlt(Uint8List elf) {
  try {
    return _reorder(Uint8List.fromList(elf));
  } on RangeError {
    throw BuildError('Cannot reorder a damaged program file.');
  }
}

Uint8List _reorder(Uint8List d) {
  final data = ByteData.sublistView(d);
  int u(int o) => data.getUint32(o, Endian.little);
  void put(int o, int v) => data.setUint32(o, v, Endian.little);
  BuildError unexpected() =>
      BuildError('Cannot reorder: unexpected program layout.');

  if (d.length < 52 || u(0) != 0x464c457f || d[4] != 1) throw unexpected();
  final phoff = u(28), phnum = data.getUint16(44, Endian.little);
  final headers = [for (var i = 0; i < phnum; i++) phoff + 32 * i];
  int header(int type) =>
      headers.firstWhere((o) => u(o) == type, orElse: () => throw unexpected());

  final tags = <int, int>{};
  for (var o = u(header(2) + 4); u(o) != 0; o += 8) {
    tags[u(o)] = o + 4;
  }
  int tag(int t) => tags[t] ?? (throw unexpected());
  final rel = u(tag(17)), relSize = u(tag(18));
  final plt = u(tag(23)), pltSize = u(tag(2));
  final start = rel + relSize, gap = plt - start;
  if (gap == 0) return d;

  final exidx = header(0x70000001);
  if (u(exidx + 8) != start || u(exidx + 16) != gap) throw unexpected();
  // Where that address is in the file: an executable is not loaded at 0.
  final at = u(exidx + 4);
  final table = d.sublist(at, at + gap);
  final moved = ByteData.sublistView(table);
  int shift(int word) => (word - pltSize) & 0x7fffffff;
  for (var i = 0; i < gap; i += 8) {
    moved.setUint32(i, shift(moved.getUint32(i, Endian.little)), Endian.little);
    final second = moved.getUint32(i + 4, Endian.little);
    if (second != 1 && second & 0x80000000 == 0) {
      moved.setUint32(i + 4, shift(second), Endian.little);
    }
  }
  d.setRange(at, at + pltSize, d.sublist(at + gap, at + gap + pltSize));
  d.setRange(at + pltSize, at + pltSize + gap, table);
  put(tag(23), start);
  put(exidx + 4, at + pltSize);
  put(exidx + 8, start + pltSize);
  put(exidx + 12, start + pltSize);

  // Section headers, for tools that read them.
  final shoff = u(32);
  final size = data.getUint16(46, Endian.little);
  final count = data.getUint16(48, Endian.little);
  for (var i = 0; i < count; i++) {
    final s = shoff + i * size;
    if (u(s + 12) == plt && u(s + 20) == pltSize) {
      put(s + 12, start);
      put(s + 16, at);
    } else if (u(s + 12) == start && u(s + 4) == 0x70000001) {
      put(s + 12, start + pltSize);
      put(s + 16, at + pltSize);
    }
  }
  return d;
}
