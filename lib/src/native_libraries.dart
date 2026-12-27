import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:code_assets/code_assets.dart';
import 'package:file/local.dart';
import 'package:hooks_runner/hooks_runner.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'errors.dart';
import 'ipk.dart';
import 'ndk.dart';

const _manifest = 'flutter_assets/NativeAssetsManifest.json';

/// Runs the build scripts (`hook/build.dart`) of the project and its packages
/// for webOS, and returns the libraries they produce, by asset ID.
Future<Map<String, File>> buildNativeLibraries(
  Directory project, {
  required File dart,
  required Directory sysroot,
  required Directory ndk,
  required Directory work,
}) async {
  const fileSystem = LocalFileSystem();
  final root = Directory(p.normalize(p.absolute(project.path)));
  final name =
      (loadYaml(File(p.join(root.path, 'pubspec.yaml')).readAsStringSync())
              as Map)['name']
          as String;
  final layout = await PackageLayout.fromWorkingDirectory(
    fileSystem,
    root.uri,
    name,
    includeDevDependencies: false,
  );
  final log = StringBuffer();
  final runner = NativeAssetsBuildRunner(
    logger: Logger.detached('hooks')
      ..level = Level.WARNING
      ..onRecord.listen((record) => log.writeln(record.message)),
    dartExecutable: dart.absolute.uri,
    fileSystem: fileSystem,
    packageLayout: layout,
    userDefines: UserDefines(
      workspacePubspec: layout.packageConfigUri.resolve('../pubspec.yaml'),
    ),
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
  return {
    for (final asset in result.success.encodedAssets)
      if (asset.isCodeAsset)
        if (asset.asCodeAsset case final code
            when code.linkMode is DynamicLoadingBundled)
          code.id: File.fromUri(code.file!),
  };
}

/// Stand-ins for the compiler tools that aim the NDK's at webOS. Build scripts
/// know the tools by their names, so the stand-ins have the same ones.
CCompilerConfig _compiler(Directory sysroot, Directory ndk, Directory work) {
  final folder = Directory(p.join(p.absolute(work.path), 'toolchain'))
    ..createSync(recursive: true);
  Uri tool(String name, List<String> arguments) {
    final file = File(p.join(folder.path, name));
    final command = [
      llvmTool(ndk, name),
      ...arguments,
    ].map((a) => "'${a.replaceAll("'", r"'\''")}'").join(' ');
    file.writeAsStringSync('#!/bin/sh\nexec $command "\$@"\n');
    final result = Process.runSync('chmod', ['+x', file.path]);
    if (result.exitCode != 0) throw BuildError('chmod: ${result.stderr}');
    return file.uri;
  }

  return CCompilerConfig(
    compiler: tool('clang', [
      '--target=arm-linux-gnueabihf',
      '--sysroot=${sysroot.absolute.path}',
      '--gcc-toolchain=${p.join(sysroot.absolute.path, 'usr')}',
      '-march=armv7-a',
      '-mfpu=neon',
      '-mfloat-abi=hard',
      '-fuse-ld=${llvmTool(ndk, 'ld.lld')}',
      '-static-libgcc',
      '-Qunused-arguments',
    ]),
    archiver: tool('llvm-ar', const []),
    linker: tool('ld.lld', const []),
  );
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
