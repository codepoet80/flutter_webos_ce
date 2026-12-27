import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_webos_ce/src/errors.dart';

Future<void> main(List<String> arguments) async {
  final build = ArgParser()
    ..addFlag(
      'yes',
      negatable: false,
      help: 'Download what is missing without asking.',
    )
    ..addOption('output', abbr: 'o', help: 'Where to write the .ipk.');
  final parser = ArgParser()..addCommand('build', build);
  try {
    final command = parser.parse(arguments).command;
    if (command == null) {
      stderr.writeln(
        'Usage: flutter_webos_ce build [--yes] [-o <dir>]\n${build.usage}',
      );
      exitCode = 64;
      return;
    }
    throw BuildError('The build command is not finished yet.');
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exitCode = 64;
  } on BuildError catch (e) {
    stderr.writeln(e.message);
    exitCode = 1;
  }
}
