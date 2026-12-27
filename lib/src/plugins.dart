import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// A package whose pubspec names a Dart class under
/// `flutter: plugin: platforms: webos:`. Flutter's own tool passes over it.
class WebOSPlugin {
  const WebOSPlugin({
    required this.name,
    required this.dartClass,
    required this.file,
    required this.implements,
  });

  final String name;

  /// Its static `registerWith()` is called before `main`.
  final String dartClass;

  /// The library that holds the class, under `lib/`.
  final String file;

  /// The plugin this is the webOS side of: itself, or the one it names.
  final String implements;
}

/// The webOS plugins among the packages in [packageConfig], by name.
List<WebOSPlugin> webosPlugins(File packageConfig) {
  final json =
      jsonDecode(packageConfig.readAsStringSync()) as Map<String, Object?>;
  final found = <WebOSPlugin>[];
  for (final package in json['packages']! as List<Object?>) {
    if (package case {
      'name': final String name,
      'rootUri': final String root,
    }) {
      // A relative root is relative to the package config.
      final folder = p.fromUri(packageConfig.absolute.uri.resolve(root));
      final pubspec = File(p.join(folder, 'pubspec.yaml'));
      if (!pubspec.existsSync()) continue;
      if (loadYaml(pubspec.readAsStringSync()) case {
        'flutter': {'plugin': final Map<Object?, Object?> plugin},
      }) {
        if (plugin case {
          'platforms': {
            'webos':
                {'dartPluginClass': final String dartClass} &&
                final Map<Object?, Object?> webos,
          },
        }) {
          found.add(
            WebOSPlugin(
              name: name,
              dartClass: dartClass,
              file: '${webos['dartFileName'] ?? '$name.dart'}',
              implements: '${plugin['implements'] ?? name}',
            ),
          );
        }
      }
    }
  }
  return found..sort((a, b) => a.name.compareTo(b.name));
}

const _register = '  static void register() {\n';

const _empty = '''
@pragma('vm:entry-point')
class _PluginRegistrant {
  @pragma('vm:entry-point')
  static void register() {
  }
}
''';

/// [flutters] plugin registrant, or a new one, which also registers [plugins],
/// after the others so that theirs is the implementation that stays.
String webosRegistrant(String? flutters, List<WebOSPlugin> plugins) {
  final source = flutters ?? _empty;
  final imports = [
    for (final plugin in plugins)
      "import 'package:${plugin.name}/${plugin.file}' "
          'as webos_${plugin.name};\n',
  ].join();
  final calls = [
    for (final plugin in plugins)
      '''
    try {
      webos_${plugin.name}.${plugin.dartClass}.registerWith();
    } catch (error) {
      print('`${plugin.name}` threw an error: \$error');
    }
''',
  ].join();
  final at = source.indexOf("@pragma('vm:entry-point')");
  return '${source.substring(0, at)}$imports\n'
      '${source.substring(at).replaceFirst(_register, '$_register'
      '    _flutterRegister();\n'
      '$calls'
      '  }\n\n'
      '  static void _flutterRegister() {\n')}';
}
