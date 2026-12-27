import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:file/local.dart';
import 'package:hooks_runner/hooks_runner.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'downloads.dart';
import 'elf.dart';
import 'errors.dart';
import 'ipk.dart';
import 'ndk.dart';
import 'sysroot.dart';

const _manifest = 'flutter_assets/NativeAssetsManifest.json';

/// Runs the build scripts (`hook/build.dart`) of the project and its packages
/// for webOS, and returns the libraries they produce, by asset ID.
Future<Map<String, File>> buildNativeLibraries(
  Directory project, {
  required File dart,
  required Directory sysroot,
  required Directory ndk,
  required Directory work,
  Set<String> skip = const {},
  Future<File> Function()? sqliteSource,
}) async {
  const fileSystem = LocalFileSystem();
  final root = Directory(p.normalize(p.absolute(project.path)));
  final name =
      (loadYaml(File(p.join(root.path, 'pubspec.yaml')).readAsStringSync())
              as Map)['name']
          as String;
  var layout = await PackageLayout.fromWorkingDirectory(
    fileSystem,
    root.uri,
    name,
    includeDevDependencies: false,
  );
  final config = File.fromUri(layout.packageConfigUri);
  final workspace = File(
    p.join(p.dirname(p.dirname(config.path)), 'pubspec.yaml'),
  );
  var settings = workspace.uri;
  if (!_hasUserDefines(workspace)) {
    final defines = await hookSettings(
      _packages(config).difference(skip),
      sqliteSource,
    );
    if (defines.isNotEmpty) {
      final own =
          File(p.join(p.absolute(work.path), 'settings', 'pubspec.yaml'))
            ..createSync(recursive: true)
            ..writeAsStringSync(
              jsonEncode({
                'name': name,
                'hooks': {'user_defines': defines},
              }),
            );
      settings = own.uri;
    }
  }
  if (skip.isNotEmpty) {
    layout = await PackageLayout.fromWorkingDirectory(
      fileSystem,
      _without(skip, config, work).uri,
      name,
      includeDevDependencies: false,
    );
  }
  final log = StringBuffer();
  final runner = NativeAssetsBuildRunner(
    logger: Logger.detached('hooks')
      ..level = Level.WARNING
      ..onRecord.listen((record) => log.writeln(record.message)),
    dartExecutable: dart.absolute.uri,
    fileSystem: fileSystem,
    packageLayout: layout,
    userDefines: UserDefines(workspacePubspec: settings),
  );
  final result = await runner.build(
    extensions: [
      CodeAssetExtension(
        targetArchitecture: Architecture.arm,
        targetOS: OS.linux,
        linkModePreference: LinkModePreference.dynamic,
        cCompiler: _compiler(sysroot, ndk, work),
      ),
    ],
    linkingEnabled: false,
  );
  if (result.isFailure) {
    throw BuildError("A package's native code did not build for webOS.\n$log");
  }
  final libraries = {
    for (final asset in result.success.encodedAssets)
      if (asset.isCodeAsset)
        if (asset.asCodeAsset case final code
            when code.linkMode is DynamicLoadingBundled)
          code.id: File.fromUri(code.file!),
  };
  // The loader on the device needs the same change to these as to the engine.
  for (final library in libraries.values) {
    library.writeAsBytesSync(reorderRelPlt(library.readAsBytesSync()));
  }
  return libraries;
}

/// What the build scripts of [packages] are told, so that they compile their
/// code here instead of downloading it.
Future<Map<String, Object>> hookSettings(
  Set<String> packages,
  Future<File> Function()? sqliteSource,
) async => {
  if (sqliteSource != null && packages.contains('sqlite3'))
    'sqlite3': {
      'source': 'source',
      'path': (await sqliteSource()).absolute.path,
      // The package's list of names to export can be newer than this SQLite;
      // the linker leaves out what is not there.
      'additional_flags': ['-Wl,--undefined-version'],
    },
  // Without the codec libraries it would download prebuilt.
  if (packages.contains('flutter_soloud'))
    'flutter_soloud': {'no_xiph_libs': true},
};

Set<String> _packages(File config) => {
  for (final package
      in (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List)
    (package as Map)['name'] as String,
};

bool _hasUserDefines(File pubspec) {
  final yaml = loadYaml(pubspec.readAsStringSync()) as Map;
  return (yaml['hooks'] as Map?)?['user_defines'] != null;
}

/// A copy of the project's package files in which the [skip]ped packages are
/// empty folders, so no build script is found for them.
Directory _without(Set<String> skip, File config, Directory work) {
  final view = Directory(p.join(p.absolute(work.path), 'packages'));
  final tool = Directory(p.join(view.path, '.dart_tool'))
    ..createSync(recursive: true);
  final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  for (final package in json['packages']! as List) {
    final entry = package as Map<String, Object?>;
    // A relative root is relative to the file being copied.
    final name = entry['name']! as String;
    // Each needs its own: two packages can't share a folder.
    final root = skip.contains(name)
        ? (Directory(
            p.join(view.path, 'skipped', name),
          )..createSync(recursive: true)).uri
        : config.uri.resolve('${entry['rootUri']}');
    entry['rootUri'] = '$root';
  }
  File(
    p.join(tool.path, 'package_config.json'),
  ).writeAsStringSync(jsonEncode(json));
  File(
    p.join(config.parent.path, 'package_graph.json'),
  ).copySync(p.join(tool.path, 'package_graph.json'));
  return view;
}

String _quoted(String argument) => "'${argument.replaceAll("'", r"'\''")}'";

/// Stand-ins for the compiler tools that aim the NDK's at webOS. Build scripts
/// know the tools by their names, so the stand-ins have the same ones.
({Uri clang, Uri clangxx, Uri archiver, Uri ranlib, Uri linker}) crossTools(
  Directory sysroot,
  Directory ndk,
  Directory work,
) {
  final folder = Directory(p.join(p.absolute(work.path), 'toolchain'))
    ..createSync(recursive: true);
  Uri tool(
    String name,
    List<String> arguments, [
    List<String> after = const [],
  ]) {
    final file = File(p.join(folder.path, name));
    final command = [llvmTool(ndk, name), ...arguments].map(_quoted).join(' ');
    file.writeAsStringSync(
      '#!/bin/sh\nexec $command "\$@" ${after.map(_quoted).join(' ')}\n',
    );
    final result = Process.runSync('chmod', ['+x', file.path]);
    if (result.exitCode != 0) throw BuildError('chmod: ${result.stderr}');
    return file.uri;
  }

  final flags = [
    '--target=arm-linux-gnueabihf',
    '--sysroot=${sysroot.absolute.path}',
    '--gcc-toolchain=${p.join(sysroot.absolute.path, 'usr')}',
    '-march=armv7-a',
    '-mfpu=neon',
    '-mfloat-abi=hard',
    '-fuse-ld=${llvmTool(ndk, 'ld.lld')}',
    '-static-libgcc',
    '-Qunused-arguments',
    ...cppFlags(sysroot),
  ];
  // Newer C libraries hold these themselves, so build scripts don't ask.
  const after = ['-Wl,--as-needed', '-lpthread', '-ldl', '-Wl,--no-as-needed'];
  return (
    clang: tool('clang', flags, after),
    clangxx: tool('clang++', ['-static-libstdc++', ...flags], after),
    archiver: tool('llvm-ar', const []),
    ranlib: tool('llvm-ranlib', const []),
    linker: tool('ld.lld', const []),
  );
}

CCompilerConfig _compiler(Directory sysroot, Directory ndk, Directory work) {
  final tools = crossTools(sysroot, ndk, work);
  return CCompilerConfig(
    compiler: tools.clang,
    archiver: tools.archiver,
    linker: tools.linker,
  );
}

/// SQLite's source file, fetched and unpacked into [cache].
Future<File> sqliteSource(Cache cache) async {
  final zip = (await cache.fetch([sqliteDownload]))[sqliteDownload.name]!;
  final name = p.basenameWithoutExtension(sqliteDownload.name);
  final file = File(p.join(cache.root.path, 'sqlite', name, 'sqlite3.c'));
  if (file.existsSync()) return file;
  final entry =
      ZipDecoder()
          .decodeBytes(zip.readAsBytesSync())
          .findFile('$name/sqlite3.c') ??
      (throw BuildError('${sqliteDownload.name} holds no sqlite3.c.'));
  file.parent.createSync(recursive: true);
  File('${file.path}.part')
    ..writeAsBytesSync(entry.readBytes()!)
    ..renameSync(file.path);
  return file;
}

/// Puts [libraries] in the package, in place of the ones `flutter build bundle`
/// made for Android, and tells the engine where they are.
void addNativeLibraries(
  Map<String, PackageFile> files,
  Map<String, File> libraries,
) {
  files.removeWhere(
    (path, _) => path.startsWith('flutter_assets/native_assets/'),
  );
  final assets = <String, List<String>>{};
  for (final MapEntry(key: id, value: library) in libraries.entries) {
    final path = 'lib/${p.basename(library.path)}';
    files[path] = PackageFile(library.readAsBytesSync(), executable: true);
    assets[id] = ['absolute', path];
  }
  files[_manifest] = PackageFile(
    Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format-version': [1, 0, 0],
          'native-assets': {'linux_arm': assets},
        }),
      ),
    ),
  );
}
