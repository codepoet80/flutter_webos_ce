import 'dart:io';

import 'package:path/path.dart' as p;

import 'errors.dart';

/// Where downloads and built runtimes are kept.
Directory defaultCacheRoot(Map<String, String> environment) => Directory(
  environment['FLUTTER_WEBOS_CE_CACHE'] ??
      p.join(environment['HOME'] ?? '.', '.cache', 'flutter_webos_ce'),
);

/// `$ANDROID_NDK_HOME`, else the newest NDK in the usual SDK folders.
Directory? findNdk(Map<String, String> environment) {
  final named = environment['ANDROID_NDK_HOME'];
  if (named != null && Directory(named).existsSync()) return Directory(named);
  final home = environment['HOME'] ?? '';
  for (final sdk in [
    environment['ANDROID_HOME'],
    p.join(home, 'Library', 'Android', 'sdk'),
    p.join(home, 'Android', 'Sdk'),
  ]) {
    if (sdk == null) continue;
    final folder = Directory(p.join(sdk, 'ndk'));
    if (!folder.existsSync()) continue;
    final versions = folder.listSync().whereType<Directory>().toList()
      ..sort((a, b) => _compare(p.basename(a.path), p.basename(b.path)));
    if (versions.isNotEmpty) return versions.last;
  }
  return null;
}

/// Says so when [ndk] has not the compiler a build needs.
void checkNdk(Directory ndk) {
  if (!File(llvmTool(ndk, 'clang')).existsSync()) {
    throw BuildError(
      '${ndk.path} is not a complete Android NDK: it has no clang. '
      'Install one, or point ANDROID_NDK_HOME at one.',
    );
  }
}

int _compare(String a, String b) {
  final x = a.split('.'), y = b.split('.');
  for (var i = 0; i < x.length && i < y.length; i++) {
    final c = (int.tryParse(x[i]) ?? 0).compareTo(int.tryParse(y[i]) ?? 0);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

/// A tool of the NDK's LLVM, such as `clang` or `ld.lld`.
String llvmTool(Directory ndk, String name) => p.join(
  ndk.path,
  'toolchains',
  'llvm',
  'prebuilt',
  Platform.isMacOS ? 'darwin-x86_64' : 'linux-x86_64',
  'bin',
  name,
);
