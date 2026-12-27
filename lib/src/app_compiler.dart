import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'downloads.dart';
import 'errors.dart';
import 'flutter_sdk.dart';
import 'plugins.dart';

/// A plugin with native code for Linux.
class NativePlugin {
  NativePlugin({
    required this.name,
    required this.path,
    required this.ffi,
    required this.implements,
  });

  /// The plugin this is the desktop side of: itself, or the one it names.
  final String implements;

  final String name;
  final Directory path;

  /// Called from Dart alone, with no side of its own in the desktop app.
  final bool ffi;
}

class CompiledApp {
  CompiledApp({
    this.aot,
    required this.assets,
    required this.icudtl,
    required this.fonts,
    required this.nativePlugins,
    this.webosPlugins = const [],
  });

  final List<WebOSPlugin> webosPlugins;

  /// The Dart code compiled for ARM. A debug build has none: its assets hold
  /// the code for the engine to compile.
  final File? aot;
  final Directory assets;
  final File icudtl;

  /// The Flutter SDK's Roboto.
  final Directory fonts;

  /// The FFI ones are built; those with a platform side do not work on webOS.
  final List<NativePlugin> nativePlugins;
}

File findPackageConfig(Directory project) {
  var folder = p.absolute(project.path);
  while (true) {
    final file = File(p.join(folder, '.dart_tool', 'package_config.json'));
    if (file.existsSync()) return file;
    if (p.dirname(folder) == folder) {
      throw BuildError('No package_config.json. Run "flutter pub get" first.');
    }
    folder = p.dirname(folder);
  }
}

List<NativePlugin> nativePluginsOf(Directory project) {
  final file = File(p.join(project.path, '.flutter-plugins-dependencies'));
  if (!file.existsSync()) return const [];
  final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  final linux =
      (json['plugins'] as Map<String, Object?>?)?['linux'] as List<Object?>? ??
      const [];
  return [
    for (final plugin in linux.cast<Map<String, Object?>>())
      if (plugin['native_build'] == true)
        NativePlugin(
          name: '${plugin['name']}',
          path: Directory('${plugin['path']}'),
          ffi: _isFfi('${plugin['path']}'),
          implements: _implements('${plugin['path']}') ?? '${plugin['name']}',
        ),
  ];
}

String? _implements(String path) {
  final pubspec = File(p.join(path, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return null;
  if (loadYaml(pubspec.readAsStringSync()) case {
    'flutter': {'plugin': {'implements': final String implements}},
  }) {
    return implements;
  }
  return null;
}

bool _isFfi(String path) {
  final pubspec = File(p.join(path, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return false;
  final yaml = loadYaml(pubspec.readAsStringSync());
  if (yaml case {
    'flutter': {
      'plugin': {'platforms': {'linux': final Map<Object?, Object?> linux}},
    },
  }) {
    return linux['ffiPlugin'] == true && linux['pluginClass'] == null;
  }
  return false;
}

Future<void> _run(
  String program,
  List<String> arguments, {
  String? folder,
}) async {
  final result = await Process.run(
    program,
    arguments,
    workingDirectory: folder,
  );
  if (result.exitCode != 0) {
    throw BuildError(
      '${p.basename(program)} failed:\n${result.stdout}${result.stderr}',
    );
  }
}

/// Builds the app's assets and its Dart code for 32-bit ARM Linux.
Future<CompiledApp> compileApp(
  FlutterSdk sdk,
  Directory project, {
  required bool Function(List<Download>) confirm,
  bool debug = false,
}) async {
  final root = p.absolute(project.path);
  final pubspec = File(p.join(root, 'pubspec.yaml')).readAsStringSync();
  final name = RegExp(
    r'^name:\s*([a-zA-Z0-9_]+)',
    multiLine: true,
  ).firstMatch(pubspec)?[1];
  if (name == null) throw BuildError('pubspec.yaml has no name.');

  await _run(p.join(sdk.root.path, 'bin', 'flutter'), [
    'build',
    'bundle',
    debug ? '--debug' : '--release',
  ], folder: root);

  final cache = p.join(sdk.root.path, 'bin', 'cache');
  final dart = p.join(cache, 'dart-sdk');
  final work = Directory(p.join(root, 'build', 'webos', 'intermediates'))
    ..createSync(recursive: true);
  final dill = p.join(work.path, 'app.dill');
  final webos = webosPlugins(findPackageConfig(project));
  await _run(p.join(dart, 'bin', 'dartaotruntime'), [
    p.join(dart, 'bin', 'snapshots', 'frontend_server_aot.dart.snapshot'),
    '--sdk-root',
    '${p.join(cache, 'artifacts', 'engine', 'common', debug ? 'flutter_patched_sdk' : 'flutter_patched_sdk_product')}/',
    '--target=flutter',
    // As `flutter attach` compiles what it reloads: the two have to match.
    if (debug) ...['--track-widget-creation', '--enable-asserts'],
    if (!debug) ...['--aot', '--tfa'],
    '-Ddart.vm.profile=false',
    '-Ddart.vm.product=${!debug}',
    // What `bool.fromEnvironment('FLUTTER_WEBOS')` reads in the app.
    '-DFLUTTER_WEBOS=true',
    '--packages',
    findPackageConfig(project).path,
    '--output-dill',
    dill,
    ...registrantArguments(project, plugins: webos, work: work),
    'package:$name/main.dart',
  ], folder: root);
  final assets = Directory(p.join(root, 'build', 'flutter_assets'));
  File? aot;
  if (debug) {
    File(dill).copySync(p.join(assets.path, 'kernel_blob.bin'));
  } else {
    aot = File(p.join(work.path, 'app.so'));
    final home = Platform.environment['HOME'] ?? '.';
    final compiler = await genSnapshot(sdk, work, home: home, confirm: confirm);
    await _run(compiler.path, [
      '--snapshot_kind=app-aot-elf',
      '--elf=${aot.path}',
      dill,
    ]);
  }

  final host = Platform.isMacOS ? 'darwin-x64' : 'linux-x64';
  return CompiledApp(
    aot: aot,
    assets: assets,
    icudtl: File(p.join(cache, 'artifacts', 'engine', host, 'icudtl.dat')),
    fonts: Directory(p.join(cache, 'artifacts', 'material_fonts')),
    nativePlugins: nativePluginsOf(project),
    webosPlugins: webos,
  );
}

/// What the frontend compiler needs to call each Dart plugin's registerWith(),
/// as `flutter build` passes it. `flutter build bundle` writes the file.
List<String> registrantArguments(
  Directory project, {
  List<WebOSPlugin> plugins = const [],
  Directory? work,
}) {
  var file = File(
    p.join(
      p.absolute(project.path),
      '.dart_tool',
      'flutter_build',
      'dart_plugin_registrant.dart',
    ),
  );
  final flutters = file.existsSync() ? file : null;
  if (plugins.isNotEmpty) {
    final source = webosRegistrant(flutters?.readAsStringSync(), plugins);
    file = File(p.join(work!.absolute.path, 'webos_plugin_registrant.dart'))
      ..writeAsStringSync(source);
  } else if (flutters == null) {
    return const [];
  }
  final uri = file.uri.toString();
  return [
    '--source',
    uri,
    '--source',
    'package:flutter/src/dart_plugin_registrant.dart',
    '-Dflutter.dart_plugin_registrant=$uri',
  ];
}

/// The compiler for ARM Linux, which Dart fetches the first time it
/// cross-compiles, after [confirm] agrees. Dart checks what it downloads.
Future<File> genSnapshot(
  FlutterSdk sdk,
  Directory work, {
  required String home,
  required bool Function(List<Download>) confirm,
}) async {
  final folder = Directory(
    p.join(home, '.dart', 'dartdev', 'sdk_cache', sdk.dartVersion),
  );
  File? find() => folder.existsSync()
      ? folder.listSync().whereType<File>().where((f) {
          final name = p.basename(f.path);
          return name.startsWith('gen_snapshot_') &&
              name.endsWith('_linux_arm');
        }).firstOrNull
      : null;
  final existing = find();
  if (existing != null) return existing;
  final wanted = Download(
    name: "Dart's gen_snapshot for ARM Linux",
    url: Uri.parse('https://storage.googleapis.com/dart-archive/'),
    sha256: '',
  );
  if (!confirm([wanted])) {
    throw BuildError(
      'Nothing was downloaded. '
      'Run again and answer yes, or pass --yes.',
    );
  }
  final stub = File(p.join(work.path, 'stub.dart'))
    ..writeAsStringSync('void main() {}\n');
  await _run(p.join(sdk.root.path, 'bin', 'cache', 'dart-sdk', 'bin', 'dart'), [
    'compile',
    'exe',
    '--target-os',
    'linux',
    '--target-arch',
    'arm',
    stub.path,
    '-o',
    p.join(work.path, 'stub'),
  ]);
  return find() ??
      (throw BuildError(
        'Dart did not provide a compiler for ARM Linux in ${folder.path}.',
      ));
}
