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
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.')
    ..addCommand('build', buildOptions);
  final usage =
      'Usage: flutter_webos_ce build [--yes] [-o <dir>]\n'
      'Run it in a Flutter project.\n\n${buildOptions.usage}';
  try {
    final parsed = parser.parse(arguments);
    final command = parsed.command;
    if (parsed.flag('help')) {
      stdout.writeln(usage);
      return;
    }
    if (command == null) {
      stderr.writeln(usage);
      exitCode = 64;
      return;
    }
    final project = Directory.current;
    final ipk = await build(
      project,
      output: Directory(command.option('output') ?? 'build/webos'),
      assumeYes: command.flag('yes'),
      progress: (step) => stdout.writeln('$step...'),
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
