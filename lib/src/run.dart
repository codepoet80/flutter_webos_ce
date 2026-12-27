import 'dart:io';

import 'package:path/path.dart' as p;

import 'build.dart';
import 'config.dart';
import 'errors.dart';
import 'flutter_sdk.dart';
import 'runtime_builder.dart';

/// The serial of the phone to use, out of what `adb devices` printed.
String pickDevice(String adbDevices, String? wanted) {
  final serials = [
    for (final line in adbDevices.split('\n'))
      if (line.trim().split(RegExp(r'\s+')) case [final serial, 'device'])
        serial,
  ];
  if (wanted != null) {
    if (serials.contains(wanted)) return wanted;
    throw BuildError('No phone "$wanted" is connected.');
  }
  return switch (serials) {
    [] => throw BuildError(
      'No phone is connected. Connect the one Lunacy is on, with USB '
      'debugging allowed.',
    ),
    [final one] => one,
    _ => throw BuildError('Name a phone with -d: ${serials.join(', ')}.'),
  };
}

/// Where the VM service of the app that wrote [log] is listening.
String? vmServiceUrl(String log) => RegExp(
  r'The Dart VM service is listening on (http://127\.0\.0\.1:\d+/\S*)',
).allMatches(log).lastOrNull?[1];

/// Installs a debug build of [project] in Lunacy on a connected phone, starts
/// it and hands over to `flutter attach`, whose exit code is returned.
Future<int> run(
  Directory project, {
  required bool assumeYes,
  String? device,
  void Function(String step)? progress,
}) async {
  progress ??= (_) {};
  final script = p.join(
    (await nativeSources()).parent.path,
    'tool',
    'lunacy.sh',
  );
  var serial = device ?? Platform.environment['ANDROID_SERIAL'];
  Future<ProcessResult> lunacy(List<String> arguments) => Process.run(
    'sh',
    [script, ...arguments],
    environment: {'ANDROID_SERIAL': ?serial},
  );
  Future<void> must(List<String> arguments) async {
    final result = await lunacy(arguments);
    if (result.exitCode != 0) {
      throw BuildError(
        '${arguments.first} failed:\n${result.stdout}${result.stderr}',
      );
    }
  }

  // Before the build: a phone that is not there shows at once.
  final devices = await lunacy(['devices']);
  if (devices.exitCode != 0) {
    throw BuildError('adb failed:\n${devices.stderr}');
  }
  serial = pickDevice('${devices.stdout}', serial);
  final id = ProjectConfig.load(project).id;
  final ipk = await build(
    project,
    output: Directory(p.join(project.path, 'build', 'webos', 'debug')),
    assumeYes: assumeYes,
    debug: true,
    progress: progress,
  );
  progress('Installing on $serial');
  await must(['stop', id]);
  await must(['install', ipk.path]);
  // The last run's log is still there, with an address that no longer answers.
  Future<String?> address() async =>
      vmServiceUrl('${(await lunacy(['log', id])).stdout}');
  final old = await address();
  progress('Starting the app');
  await must(['launch', id]);
  String? url;
  for (var tries = 0; url == null && tries < 60; tries++) {
    await Future<void>.delayed(const Duration(seconds: 1));
    final found = await address();
    if (found != old) url = found;
  }
  if (url == null) {
    throw BuildError(
      'The app did not start. Its log is /media/internal/$id.log on the phone.',
    );
  }

  final sdk = await FlutterSdk.locate();
  // Ctrl-C reaches flutter too: it is left to end the session.
  final interrupt = ProcessSignal.sigint.watch().listen((_) {});
  try {
    final attach = await Process.start(
      p.join(sdk.root.path, 'bin', 'flutter'),
      [
        'attach',
        '-d',
        serial,
        '--debug-url',
        url,
        '--dart-define=FLUTTER_WEBOS=true',
      ],
      workingDirectory: project.path,
      mode: ProcessStartMode.inheritStdio,
    );
    return await attach.exitCode;
  } finally {
    await interrupt.cancel();
  }
}
