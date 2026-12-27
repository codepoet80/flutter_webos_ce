import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'downloads.dart';
import 'errors.dart';
import 'flutter_sdk.dart';

class CompiledApp {
  CompiledApp({
    required this.aot,
    required this.assets,
    required this.icudtl,
    required this.nativePlugins,
  });

  final File aot;
  final Directory assets;
  final File icudtl;

  /// Plugins with native code, which does not run on webOS yet.
  final List<String> nativePlugins;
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

List<String> nativePluginsOf(Directory project) {
  final file = File(p.join(project.path, '.flutter-plugins-dependencies'));
  if (!file.existsSync()) return const [];
  final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
  final linux =
      (json['plugins'] as Map<String, Object?>?)?['linux'] as List<Object?>? ??
      const [];
  return [
    for (final plugin in linux.cast<Map<String, Object?>>())
      if (plugin['native_build'] == true) '${plugin['name']}',
  ];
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
Future<CompiledApp> compileApp(FlutterSdk sdk, Directory project) async {
  if (sdk.engineRevision != engineRevision) {
    throw BuildError(
      'Your Flutter uses engine ${sdk.engineRevision}, which has no webOS engine yet. '
      'Supported: $engineRevision (Flutter 3.50.3).',
    );
  }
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
    '--release',
  ], folder: root);

  final cache = p.join(sdk.root.path, 'bin', 'cache');
  final dart = p.join(cache, 'dart-sdk');
  final work = Directory(p.join(root, 'build', 'webos', 'intermediates'))
    ..createSync(recursive: true);
  final dill = p.join(work.path, 'app.dill');
  final aot = File(p.join(work.path, 'app.so'));
  await _run(p.join(dart, 'bin', 'dartaotruntime'), [
    p.join(dart, 'bin', 'snapshots', 'frontend_server_aot.dart.snapshot'),
    '--sdk-root',
    '${p.join(cache, 'artifacts', 'engine', 'common', 'flutter_patched_sdk_product')}/',
    '--target=flutter',
    '--aot',
    '--tfa',
    '-Ddart.vm.product=true',
    '--packages',
    findPackageConfig(project).path,
    '--output-dill',
    dill,
    'package:$name/main.dart',
  ], folder: root);
  await _run((await _genSnapshot(sdk, work)).path, [
    '--snapshot_kind=app-aot-elf',
    '--elf=${aot.path}',
    dill,
  ]);

  final host = Platform.isMacOS ? 'darwin-x64' : 'linux-x64';
  return CompiledApp(
    aot: aot,
    assets: Directory(p.join(root, 'build', 'flutter_assets')),
    icudtl: File(p.join(cache, 'artifacts', 'engine', host, 'icudtl.dat')),
    nativePlugins: nativePluginsOf(project),
  );
}

/// The compiler for ARM Linux, which Dart fetches the first time it cross-compiles.
Future<File> _genSnapshot(FlutterSdk sdk, Directory work) async {
  final folder = Directory(
    p.join(
      Platform.environment['HOME'] ?? '.',
      '.dart',
      'dartdev',
      'sdk_cache',
      sdk.dartVersion,
    ),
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
