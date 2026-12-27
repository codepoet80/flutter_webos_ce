import 'dart:convert';
import 'dart:io';

import 'downloads.dart';
import 'errors.dart';
import 'flutter_sdk.dart';

const bugReportUrl = 'https://github.com/hanskokx/flutter_webos_ce/issues';

/// The ARM engine for Flutter's engine [revision]: the pinned one, or else the
/// one published for it, with the checksum GitHub gives for that file.
Future<Download> engineFor(
  String revision, {
  bool debug = false,
  Uri? api,
}) async {
  if (revision == engineRevision) {
    return debug ? engineDebugDownload : engineDownload;
  }
  final engineFile =
      'engine-armv7-generic-${debug ? 'debug' : 'release'}.tar.xz';
  api ??= Uri.parse('https://api.github.com/repos/ardera/flutter-ci');
  final url = Uri.parse('$api/releases/tags/engine%2F$revision');
  final client = HttpClient()..userAgent = 'flutter_webos_ce';
  try {
    final response = await (await client.getUrl(url)).close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode == 404) {
      throw BuildError(
        'No ARM engine is published for your Flutter\'s engine, $revision. '
        'Try another Flutter version; stable releases usually have one.',
      );
    }
    if (response.statusCode != 200) {
      throw BuildError('$url answered ${response.statusCode}.');
    }
    final release = jsonDecode(body) as Map<String, Object?>;
    for (final asset in (release['assets']! as List<Object?>)) {
      if (asset case {
        'name': final String name,
        'browser_download_url': final String download,
      } when name == engineFile) {
        final digest = asset['digest'];
        if (digest is! String || !digest.startsWith('sha256:')) {
          throw BuildError(
            'The engine for $revision is published without a checksum, '
            'so it is not used.',
          );
        }
        return Download(
          name: debug ? 'engine-debug.tar.xz' : 'engine.tar.xz',
          url: Uri.parse(download),
          sha256: digest.substring('sha256:'.length),
        );
      }
    }
    throw BuildError('The release for engine $revision has no $engineFile.');
  } on IOException catch (e) {
    throw BuildError('Could not look up the engine at $url: $e');
  } finally {
    client.close();
  }
}

/// Runs [body], and asks for a bug report if it fails.
Future<T> reportingFailures<T>(
  FlutterSdk sdk,
  Future<T> Function() body,
) async {
  String request(Object what) =>
      '$what\n\n'
      'If this looks like a fault in flutter_webos_ce, please report it at\n'
      '$bugReportUrl\n'
      'with this output. Flutter engine ${sdk.engineRevision}, '
      'Dart ${sdk.dartVersion}, ${Platform.operatingSystem}.';
  try {
    return await body();
  } on BuildError catch (e) {
    throw BuildError(request(e.message));
  } on Object catch (e, stack) {
    throw BuildError(request('$e\n$stack'));
  }
}
