import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'errors.dart';

/// The installed Flutter the app is built with.
class FlutterSdk {
  FlutterSdk({
    required this.root,
    required this.engineRevision,
    required this.dartVersion,
  });

  final Directory root;
  final String engineRevision;
  final String dartVersion;

  /// The SDK's Dart program.
  File get dart =>
      File(p.join(root.path, 'bin', 'cache', 'dart-sdk', 'bin', 'dart'));

  static Future<FlutterSdk> locate() async {
    try {
      final result = await Process.run('flutter', ['--version', '--machine']);
      final text = result.stdout as String;
      final json =
          jsonDecode(
                text.substring(text.indexOf('{'), text.lastIndexOf('}') + 1),
              )
              as Map<String, Object?>;
      return FlutterSdk(
        root: Directory(json['flutterRoot']! as String),
        engineRevision: json['engineRevision']! as String,
        dartVersion: '${json['dartSdkVersion']}'.split(' ').first,
      );
    } on Object catch (e) {
      throw BuildError(
        'Could not ask Flutter for its version. Is flutter on your PATH? ($e)',
      );
    }
  }
}
