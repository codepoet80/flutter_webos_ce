import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'errors.dart';

/// A file fetched from a fixed address, accepted only with this checksum.
class Download {
  const Download({required this.name, required this.url, required this.sha256});

  final String name;
  final Uri url;
  final String sha256;
}

const engineRevision = '95122026668d749d712dbdb069255e7385e5029f';

final engineDownload = Download(
  name: 'engine.tar.xz',
  url: Uri.parse(
    'https://github.com/ardera/flutter-ci/releases/download/engine/'
    '$engineRevision/engine-armv7-generic-release.tar.xz',
  ),
  sha256: '0b0f7c3d7b5288d6ec64f8bfb967e982d94023f2637104d4a75ff577754070f5',
);

/// The engine that runs Dart code as it is, with the VM service hot reload uses.
final engineDebugDownload = Download(
  name: 'engine-debug.tar.xz',
  url: Uri.parse(
    'https://github.com/ardera/flutter-ci/releases/download/engine/'
    '$engineRevision/engine-armv7-generic-debug.tar.xz',
  ),
  sha256: '6f9db937e0d1ea1a8b5334b035f1010c4d72182af226128b155e4bf381e1703c',
);

/// SQLite's source as one file: the version the sqlite3 package builds.
final sqliteDownload = Download(
  name: 'sqlite-amalgamation-3500200.zip',
  url: Uri.parse('https://sqlite.org/2025/sqlite-amalgamation-3500200.zip'),
  sha256: '387991de2834b5da2894119ff4173a9ea0779ea55ebcf53d9a40b24d1dc2484e',
);

Download _debian(String name, String sha1, String sha256) => Download(
  name: name,
  url: Uri.parse('https://snapshot.debian.org/file/$sha1'),
  sha256: sha256,
);

/// Debian jessie's C library and the headers and compiler files that go with it,
/// and buster's C++ library, the oldest with C++17, which is linked into what
/// needs it.
final sysrootDownloads = [
  _debian(
    'libc6.deb',
    'ff5c704419bd61c94d9751726f454529f4deda76',
    'ccfc4a10a1654454ad07ac381d55dc1bfe0787ebbcd87b42ac05402777ce41b5',
  ),
  _debian(
    'libc6-dev.deb',
    '04a6bda3f137b6707218917e093e9ebd057fb201',
    'b5af7102716127343a82dfdb42e5b9cd9dc28e28fc14653e0db8f9efdd1fe0a9',
  ),
  _debian(
    'linux-libc-dev.deb',
    'aeb93c89612611dc2d17a62ef39ce7dc338ec330',
    '727508a097463e3f0dd28e46f8bf80f4be7921729ecdca081949243a357e89e0',
  ),
  _debian(
    'libgcc-dev.deb',
    'd0fdc9d1b717ec775087b55516ab8e2ca2c1cf22',
    'f4af3b766ae50185d8c94933bfb369266aeb4b9288916d2c9789bf0283f3df5a',
  ),
  Download(
    name: 'libstdcxx.deb',
    url: Uri.parse(
      'http://archive.debian.org/debian/pool/main/g/gcc-8/'
      'libstdc++-8-dev_8.3.0-6_armhf.deb',
    ),
    sha256: '24bd1c1164ec7dbbd69481df54b0051c68885c6864ca032b14ee71d767086cbc',
  ),
];

/// Whether to go ahead with [missing]: never without a person to ask or --yes.
bool confirmDownloads(
  List<Download> missing, {
  required bool assumeYes,
  bool? hasTerminal,
  String? Function()? readLine,
  StringSink? out,
}) {
  out ??= stdout;
  out.writeln('These files are needed:');
  for (final d in missing) {
    out.writeln('  ${d.name}  ${d.url}');
  }
  if (assumeYes) return true;
  if (!(hasTerminal ?? stdin.hasTerminal)) return false;
  out.write('Download them? [y/N] ');
  final answer = (readLine ?? stdin.readLineSync)()?.trim().toLowerCase();
  return answer == 'y' || answer == 'yes';
}

class Cache {
  Cache(this.root, {required this.confirm, HttpClient? client})
    : _client = client;

  final Directory root;
  final bool Function(List<Download>) confirm;
  final HttpClient? _client;

  File _file(Download d) => File(
    p.join(root.path, 'downloads', '${d.sha256.substring(0, 12)}-${d.name}'),
  );

  /// The files, keyed by name, downloading those not here yet after asking.
  Future<Map<String, File>> fetch(List<Download> downloads) async {
    final missing = [
      for (final d in downloads)
        if (!_file(d).existsSync()) d,
    ];
    if (missing.isNotEmpty) {
      if (!confirm(missing)) {
        throw BuildError(
          'Nothing was downloaded. '
          'Run again and answer yes, or pass --yes.',
        );
      }
      final client = _client ?? HttpClient();
      try {
        for (final d in missing) {
          await _download(client, d);
        }
      } finally {
        if (_client == null) client.close();
      }
    }
    return {for (final d in downloads) d.name: _file(d)};
  }

  Future<void> _download(HttpClient client, Download d) async {
    final file = _file(d);
    file.parent.createSync(recursive: true);
    // A folder of its own, so that two builds at once don't collide.
    final partFolder = file.parent.createTempSync('part-');
    final part = File(p.join(partFolder.path, d.name));
    try {
      final response = await (await client.getUrl(d.url)).close();
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw BuildError('${d.url} answered ${response.statusCode}.');
      }
      await response.pipe(part.openWrite());
      final hash = await sha256.bind(part.openRead()).first;
      if ('$hash' != d.sha256) {
        throw BuildError(
          '${d.name} arrived damaged or changed (wrong checksum).',
        );
      }
      part.renameSync(file.path);
    } on IOException catch (e) {
      throw BuildError('Could not download ${d.url}: $e');
    } finally {
      partFolder.deleteSync(recursive: true);
    }
  }
}
