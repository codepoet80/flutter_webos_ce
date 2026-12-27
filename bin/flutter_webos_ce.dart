import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_webos_ce/src/build.dart';
import 'package:flutter_webos_ce/src/errors.dart';

Future<void> main(List<String> arguments) async {
  final buildOptions = ArgParser()
    ..addFlag(
      'yes',
      negatable: false,
      help: 'Download what is missing without asking.',
    )
    ..addOption('output', abbr: 'o', help: 'Where to write the .ipk.');
  final parser = ArgParser()..addCommand('build', buildOptions);
  try {
    final command = parser.parse(arguments).command;
    if (command == null) {
      stderr.writeln(
        'Usage: flutter_webos_ce build [--yes] [-o <dir>]\n${buildOptions.usage}',
      );
      exitCode = 64;
      return;
    }
    final project = Directory.current;
    final ipk = await build(
      project,
      output: Directory(command.option('output') ?? 'build/webos'),
      assumeYes: command.flag('yes'),
    );
    stdout.writeln('Built ${ipk.path}');
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 64;
  } on BuildError catch (e) {
    stderr.writeln(e.message);
    exitCode = 1;
  }
}
