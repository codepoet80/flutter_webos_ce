import 'dart:io';

/// Makes a Flutter app at [path] that shows a number worked out in C, by a
/// package of its own with a build script.
Future<void> createNativeApp(String path) async {
  Future<void> flutter(List<String> arguments, [String? folder]) async {
    final result = await Process.run(
      'flutter',
      arguments,
      workingDirectory: folder,
    );
    if (result.exitCode != 0) throw StateError('${result.stderr}');
  }

  void write(String file, String text) => File('$path/$file')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  await flutter(['create', '--platforms', 'linux', path]);
  write('answer/pubspec.yaml', '''
name: answer
environment:
  sdk: ^3.10.0
dependencies:
  code_assets: any
  hooks: any
  native_toolchain_c: any
''');
  write('answer/hook/build.dart', '''
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) => build(args, (input, output) async {
  await CBuilder.library(
    name: 'answer',
    assetName: 'answer.dart',
    sources: ['src/answer.c'],
  ).run(input: input, output: output);
});
''');
  write('answer/src/answer.c', 'int answer(int x) { return x * 21; }\n');
  write('answer/lib/answer.dart', '''
import 'dart:ffi';

@Native<Int Function(Int)>()
external int answer(int x);
''');
  write('lib/main.dart', '''
import 'package:answer/answer.dart';
import 'package:flutter/material.dart';

void main() => runApp(
  MaterialApp(
    home: Scaffold(body: Center(child: Text('C says \${answer(2)}'))),
  ),
);
''');
  await flutter([
    'pub',
    'add',
    'answer',
    '--path',
    'answer',
    '--offline',
  ], path);
}
