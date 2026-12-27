import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'app_compiler.dart';
import 'cmake_plugins.dart';
import 'config.dart';
import 'downloads.dart';
import 'elf.dart';
import 'engines.dart';
import 'errors.dart';
import 'flutter_sdk.dart';
import 'fonts.dart';
import 'ipk.dart';
import 'native_libraries.dart';
import 'ndk.dart';
import 'runtime_builder.dart';
import 'sysroot.dart';

const _notices = '''
This app was packaged with flutter_webos_ce and carries these third-party pieces, each under
its own license:
- GNU C Library 2.19 (lib/ld, lib/libc.so.6 and friends), LGPL 2.1 or later. Unmodified Debian
  build; source: https://snapshot.debian.org/package/glibc/2.19-18%2Bdeb8u10/
- Flutter engine (lib/libflutter_engine.so), BSD 3-Clause, with two sections reordered after the
  build. The licenses of what it and the app include are in flutter_assets/NOTICES.Z.
- Graphics forwarding code from Lunacy by webOS Archive, Apache 2.0:
  https://github.com/webOSArchive/Lunacy
- Roboto, unless the app bundles its own: Apache 2.0, the license text below.
''';

/// Builds [project] into an `.ipk` in [output]. A [debug] package runs the Dart
/// code as it is, so that `flutter attach` can hot reload it.
Future<File> build(
  Directory project, {
  required Directory output,
  required bool assumeYes,
  bool debug = false,
  void Function(String step)? progress,
}) async {
  progress ??= (_) {};
  final config = ProjectConfig.load(project);
  final ndk =
      findNdk(Platform.environment) ??
      (throw BuildError(
        'No Android NDK found. Install one, or set ANDROID_NDK_HOME.',
      ));
  checkNdk(ndk);
  bool confirm(List<Download> missing) =>
      confirmDownloads(missing, assumeYes: assumeYes);
  // The app comes first: what is wrong with it shows before anything is downloaded.
  final sdk = await FlutterSdk.locate();
  if (sdk.engineRevision != engineRevision) {
    progress('Note: this Flutter version has not been tried with this tool');
  }
  return reportingFailures(
    sdk,
    () =>
        _package(project, output, config, ndk, sdk, confirm, progress!, debug),
  );
}

Future<File> _package(
  Directory project,
  Directory output,
  ProjectConfig config,
  Directory ndk,
  FlutterSdk sdk,
  bool Function(List<Download>) confirm,
  void Function(String step) progress,
  bool debug,
) async {
  progress('Compiling the app');
  final app = await compileApp(sdk, project, confirm: confirm, debug: debug);
  final covered = {for (final plugin in app.webosPlugins) plugin.implements};
  final platformPlugins = [
    for (final plugin in app.nativePlugins)
      if (!plugin.ffi && !covered.contains(plugin.implements)) plugin.name,
  ];
  if (platformPlugins.isNotEmpty) {
    stderr.writeln(
      'Warning: these plugins have a platform side and will not work on webOS '
      'yet: ${platformPlugins.join(', ')}',
    );
  }
  final cacheRoot = defaultCacheRoot(Platform.environment);
  progress('Preparing the runtime');
  final runtime = await buildRuntime(
    cache: Cache(cacheRoot, confirm: confirm),
    engineRevision: sdk.engineRevision,
    ndk: ndk,
  );

  final files = <String, PackageFile>{};
  void add(String path, File file, {bool executable = false}) =>
      files[path] = PackageFile(file.readAsBytesSync(), executable: executable);
  Iterable<(String, File)> under(Directory folder) => folder
      .listSync(recursive: true)
      .whereType<File>()
      .map(
        (f) => (
          p.posix.joinAll(p.split(p.relative(f.path, from: folder.path))),
          f,
        ),
      );
  for (final (path, file) in under(runtime)) {
    add(path, file, executable: true);
  }
  for (final (path, file) in under(app.assets)) {
    add('flutter_assets/$path', file);
  }
  addFallbackFont(files, app.fonts);
  final downloads = Cache(cacheRoot, confirm: confirm);
  progress('Building native code');
  final sysroot = await assembleSysroot(downloads);
  final work = Directory(
    p.join(project.path, 'build', 'webos', 'intermediates'),
  );
  addNativeLibraries(
    files,
    await buildNativeLibraries(
      project,
      dart: sdk.dart,
      sysroot: sysroot,
      ndk: ndk,
      work: work,
      skip: config.skipNative,
      sqliteSource: () => sqliteSource(downloads),
    ),
  );
  for (final library in await buildCmakePlugins(
    [
      for (final plugin in app.nativePlugins)
        if (plugin.ffi && !config.skipNative.contains(plugin.name)) plugin,
    ],
    sysroot: sysroot,
    ndk: ndk,
    work: work,
    environment: Platform.environment,
  )) {
    // Where the loader looks when Dart opens a library by its name.
    files['lib/${p.basename(library.path)}'] = PackageFile(
      reorderRelPlt(library.readAsBytesSync()),
      executable: true,
    );
  }
  progress('Packaging');
  if (app.aot case final aot?) {
    add('app.so', aot);
  } else {
    files['lib/libflutter_engine.so'] = PackageFile(
      await debugEngine(downloads, sdk.engineRevision),
      executable: true,
    );
  }
  // The launcher starts the software program when this file is there.
  if (config.softwareRenderer) files['software'] = PackageFile(Uint8List(0));
  add('icudtl.dat', app.icudtl);
  files['icon.png'] = PackageFile(
    config.icon?.readAsBytesSync() ?? placeholderIcon(),
  );
  if (config.splashIcon case final splash?) add('splashicon.png', splash);
  if (config.accountIconSmall case final icon?) add('account-32.png', icon);
  if (config.accountIcon case final icon?) add('account-48.png', icon);
  for (final type in config.accountTypes) {
    if (type.iconSmall case final icon?) {
      add('account-${type.key}-32.png', icon);
    }
    if (type.icon case final icon?) add('account-${type.key}-48.png', icon);
  }
  files['NOTICES.txt'] = PackageFile(
    utf8.encode(await _noticesWithLicenses(cacheRoot)),
  );

  output.createSync(recursive: true);
  return File(p.join(output.path, '${config.id}_${config.version}_armv7.ipk'))
    ..writeAsBytesSync(buildIpk(config: config, appFiles: files));
}

/// The notices followed by the license texts that have to travel with the code.
Future<String> _noticesWithLicenses(Directory cacheRoot) async {
  final native = await nativeSources();
  final texts = [
    File(
      p.join(
        cacheRoot.path,
        'sysroot',
        'usr',
        'share',
        'doc',
        'libc6',
        'copyright',
      ),
    ),
    File(p.join(native.path, 'vendor', 'glibc', 'COPYING.LIB')),
    File(p.join(native.path, 'vendor', 'lunacy', 'LICENSE')),
  ];
  return [
    _notices,
    for (final file in texts) file.readAsStringSync(),
  ].join('\n${'=' * 72}\n\n');
}

/// A plain 64x64 square, for an app that names no icon.
Uint8List placeholderIcon() {
  const side = 64;
  Uint8List chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    final out = ByteData(12 + data.length)..setUint32(0, data.length);
    out.buffer.asUint8List().setAll(4, body);
    out.setUint32(8 + data.length, getCrc32(body));
    return out.buffer.asUint8List();
  }

  final header = ByteData(13)
    ..setUint32(0, side)
    ..setUint32(4, side)
    ..setUint8(8, 8) // bits per channel
    ..setUint8(9, 2); // red, green, blue
  final row = [
    0,
    for (var x = 0; x < side; x++) ...[0x02, 0x56, 0x9b],
  ];
  return Uint8List.fromList([
    0x89,
    0x50,
    0x4e,
    0x47,
    0x0d,
    0x0a,
    0x1a,
    0x0a,
    ...chunk('IHDR', header.buffer.asUint8List()),
    ...chunk(
      'IDAT',
      const ZLibEncoder().encodeBytes([for (var y = 0; y < side; y++) ...row]),
    ),
    ...chunk('IEND', const []),
  ]);
}
