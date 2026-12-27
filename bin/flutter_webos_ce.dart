import 'dart:io';

import 'package:args/args.dart';
import 'package:flutter_webos_ce/src/build.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:flutter_webos_ce/src/run.dart';

Future<void> main(List<String> arguments) async {
  final buildOptions = ArgParser()
    ..addFlag(
      'yes',
      negatable: false,
      help: 'Download what is missing without asking.',
    )
    ..addOption('output', abbr: 'o', help: 'Where to write the .ipk.');
  final runOptions = ArgParser()
    ..addFlag(
      'yes',
      negatable: false,
      help: 'Download what is missing without asking.',
    )
    ..addOption('device', abbr: 'd', help: "The phone's adb serial.");
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.')
    ..addCommand('build', buildOptions)
    ..addCommand('run', runOptions);
  final usage =
      'Usage: flutter_webos_ce build [--yes] [-o <dir>]\n'
      '       flutter_webos_ce run [--yes] [-d <serial>]\n'
      'Run it in a Flutter project. "run" starts a debug build in Lunacy on a\n'
      'connected phone, with hot reload.\n\n'
      'build:\n${buildOptions.usage}\n\nrun:\n${runOptions.usage}';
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
    void progress(String step) => stdout.writeln('$step...');
    if (command.name == 'run') {
      exitCode = await run(
        project,
        assumeYes: command.flag('yes'),
        device: command.option('device'),
        progress: progress,
      );
      return;
    }
    final ipk = await build(
      project,
      output: Directory(command.option('output') ?? 'build/webos'),
      assumeYes: command.flag('yes'),
      progress: progress,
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
