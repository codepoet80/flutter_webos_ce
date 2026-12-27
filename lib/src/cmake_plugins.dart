import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'app_compiler.dart';
import 'errors.dart';
import 'native_libraries.dart';

/// `cmake` on the path, else the newest one in the Android SDK.
File? findCmake(Map<String, String> environment) {
  for (final folder in (environment['PATH'] ?? '').split(':')) {
    final file = File(p.join(folder, 'cmake'));
    if (folder.isNotEmpty && file.existsSync()) return file;
  }
  final home = environment['HOME'] ?? '.';
  for (final sdk in [
    ?environment['ANDROID_HOME'],
    p.join(home, 'Library', 'Android', 'sdk'),
    p.join(home, 'Android', 'Sdk'),
  ]) {
    final versions = Directory(p.join(sdk, 'cmake'));
    if (!versions.existsSync()) continue;
    List<int> parts(Directory folder) => [
      for (final part in p.basename(folder.path).split('.'))
        int.tryParse(part) ?? 0,
    ];
    final found = versions.listSync().whereType<Directory>().toList()
      ..sort((a, b) {
        final (x, y) = (parts(a), parts(b));
        for (var i = 0; i < x.length && i < y.length; i++) {
          if (x[i] != y[i]) return y[i].compareTo(x[i]);
        }
        return y.length.compareTo(x.length);
      });
    for (final version in found) {
      final file = File(p.join(version.path, 'bin', 'cmake'));
      if (file.existsSync()) return file;
    }
  }
  return null;
}

/// Builds the FFI [plugins]' `linux/CMakeLists.txt` for webOS, as
/// `flutter build linux` does for a desktop, and returns the libraries each
/// says to ship.
Future<List<File>> buildCmakePlugins(
  List<NativePlugin> plugins, {
  required Directory sysroot,
  required Directory ndk,
  required Directory work,
  required Map<String, String> environment,
}) async {
  if (plugins.isEmpty) return const [];
  final cmake =
      findCmake(environment) ??
      (throw BuildError(
        'These plugins are built with CMake, which was not found: '
        '${plugins.map((plugin) => plugin.name).join(', ')}. Install it, or '
        "add it from the Android SDK's SDK Tools.",
      ));
  final tools = crossTools(sysroot, ndk, work);
  final root = sysroot.absolute.path;
  return [
    for (final plugin in plugins)
      ...await _build(
        plugin,
        cmake,
        work,
        [
          '-DCMAKE_SYSTEM_NAME=Linux',
          '-DCMAKE_SYSTEM_PROCESSOR=arm',
          '-DCMAKE_C_COMPILER=${tools.clang.toFilePath()}',
          '-DCMAKE_CXX_COMPILER=${tools.clangxx.toFilePath()}',
          '-DCMAKE_AR=${tools.archiver.toFilePath()}',
          '-DCMAKE_RANLIB=${tools.ranlib.toFilePath()}',
          // What the computer has installed is of no use on the device.
          '-DCMAKE_FIND_ROOT_PATH=$root',
          '-DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER',
          '-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY',
          '-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY',
          '-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY',
          '-DCMAKE_BUILD_TYPE=Release',
          '-DCMAKE_SKIP_RPATH=ON',
          '-DCMAKE_POLICY_VERSION_MINIMUM=3.5',
        ],
        {
          'PKG_CONFIG_LIBDIR': p.join(
            root,
            'usr',
            'lib',
            'arm-linux-gnueabihf',
            'pkgconfig',
          ),
        },
      ),
  ];
}

Future<List<File>> _build(
  NativePlugin plugin,
  File cmake,
  Directory work,
  List<String> options,
  Map<String, String> environment,
) async {
  final folder = Directory(p.join(p.absolute(work.path), 'cmake', plugin.name));
  // A cache from another toolchain or plugin version would be reused.
  if (folder.existsSync()) folder.deleteSync(recursive: true);
  final build = p.join(folder.path, 'build');
  final list = p.join(build, 'libraries.txt');
  File(p.join(folder.path, 'CMakeLists.txt'))
    ..createSync(recursive: true)
    ..writeAsStringSync('''
cmake_minimum_required(VERSION 3.14)
project(webos_plugin LANGUAGES C CXX)
add_subdirectory(${jsonEncode(p.join(plugin.path.path, 'linux'))} plugin)
file(GENERATE OUTPUT ${jsonEncode(list)} CONTENT "\$<JOIN:\${${plugin.name}_bundled_libraries},\\n>")
''');
  for (final arguments in [
    ['-S', folder.path, '-B', build, ...options],
    ['--build', build, '--parallel'],
  ]) {
    final result = await Process.run(
      cmake.path,
      arguments,
      environment: environment,
    );
    if (result.exitCode != 0) {
      throw BuildError(
        "The plugin ${plugin.name}'s native code did not build for webOS. "
        'To leave it out, add it to skip_native.\n'
        '${result.stdout}${result.stderr}',
      );
    }
  }
  return [
    for (final line in File(list).readAsLinesSync())
      if (line.isNotEmpty) _forArm(plugin, File(line)),
  ];
}

/// Plugins can ship ready-made libraries, which are for a desktop computer.
File _forArm(NativePlugin plugin, File library) {
  final header = library.openSync();
  try {
    final bytes = header.readSync(20);
    const elf = [0x7f, 0x45, 0x4c, 0x46];
    if (bytes.length == 20 &&
        List.generate(4, (i) => bytes[i] == elf[i]).every((same) => same) &&
        bytes[18] == 40) {
      return library;
    }
  } finally {
    header.closeSync();
  }
  throw BuildError(
    'The plugin ${plugin.name} ships ${p.basename(library.path)}, which is not '
    'built for ARM. To leave it out, add it to skip_native.',
  );
}
