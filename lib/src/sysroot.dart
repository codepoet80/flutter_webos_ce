import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'downloads.dart';
import 'errors.dart';

const _gcc = 'usr/lib/gcc/arm-linux-gnueabihf/8';

/// Where the C++ headers and static library are, in a [sysroot].
List<String> cppFlags(Directory sysroot) => [
  '-nostdinc++',
  // The headers were set up for a newer glibc: this one declares isinf and
  // isnan itself.
  '-D_GLIBCXX_HAVE_OBSOLETE_ISINF=1',
  '-D_GLIBCXX_HAVE_OBSOLETE_ISNAN=1',
  for (final headers in [
    'usr/include/c++/8',
    'usr/include/arm-linux-gnueabihf/c++/8',
  ]) ...['-cxx-isystem', p.join(sysroot.path, headers)],
  '-L${p.join(sysroot.path, _gcc)}',
];

/// The folder the ARM programs are compiled against.
Future<Directory> assembleSysroot(Cache cache) async {
  final root = Directory(p.join(cache.root.path, 'sysroot'));
  final complete = File(p.join(root.path, '.complete'));
  final stamp = sysrootDownloads.map((d) => d.sha256).join('\n');
  if (complete.existsSync() && complete.readAsStringSync() == stamp) {
    return root;
  }
  final files = await cache.fetch(sysrootDownloads);
  if (root.existsSync()) root.deleteSync(recursive: true);
  root.createSync(recursive: true);
  for (final d in sysrootDownloads) {
    unpackDeb(files[d.name]!.readAsBytesSync(), root);
  }
  // Without the link to a shared C++ library, which no device has, the linker
  // takes the static one.
  final shared = Link(p.join(root.path, _gcc, 'libstdc++.so'));
  if (shared.existsSync()) shared.deleteSync();
  complete.writeAsStringSync(stamp);
  return root;
}

/// Unpacks a Debian package's files into [root], keeping every link inside it.
void unpackDeb(Uint8List deb, Directory root) {
  final members = _members(deb);
  final Uint8List payload;
  if (members['data.tar.xz'] case final xz?) {
    payload = XZDecoder().decodeBytes(xz);
  } else if (members['data.tar.gz'] case final gz?) {
    payload = GZipDecoder().decodeBytes(gz);
  } else {
    throw BuildError('Not a package this tool can unpack.');
  }
  final tar = TarDecoder().decodeBytes(payload);
  String inside(String path) {
    final full = p.normalize(p.join(root.path, path));
    if (!p.isWithin(root.path, full) && !p.equals(root.path, full)) {
      throw BuildError('The package holds a path outside its folder: $path');
    }
    return full;
  }

  for (final entry in tar) {
    final path = inside(entry.name);
    if (entry.isSymbolicLink) {
      var target = entry.symbolicLink!;
      if (p.posix.isAbsolute(target)) {
        target = p.relative(inside('.$target'), from: p.dirname(path));
      } else {
        inside(p.relative(p.join(p.dirname(path), target), from: root.path));
      }
      Directory(p.dirname(path)).createSync(recursive: true);
      final link = Link(path);
      if (link.existsSync()) link.deleteSync();
      link.createSync(target);
    } else if (entry.isFile) {
      File(path)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(entry.readBytes() ?? Uint8List(0));
    } else {
      Directory(path).createSync(recursive: true);
    }
  }
}

Map<String, Uint8List> _members(Uint8List ar) {
  final members = <String, Uint8List>{};
  var at = 8;
  while (at + 60 <= ar.length) {
    final name = ascii
        .decode(ar.sublist(at, at + 16))
        .trim()
        .replaceAll('/', '');
    final size = int.parse(ascii.decode(ar.sublist(at + 48, at + 58)).trim());
    members[name] = ar.sublist(at + 60, at + 60 + size);
    at += 60 + size + size % 2;
  }
  return members;
}
