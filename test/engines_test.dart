import 'dart:convert';
import 'dart:io';

import 'package:flutter_webos_ce/src/downloads.dart';
import 'package:flutter_webos_ce/src/engines.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:flutter_webos_ce/src/flutter_sdk.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  var status = 200;
  Object? digest = 'sha256:abc';
  final asked = <String>[];
  setUp(() async {
    status = 200;
    digest = 'sha256:abc';
    asked.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      asked.add(r.uri.toString());
      r.response
        ..statusCode = status
        ..write(
          jsonEncode({
            'assets': [
              {'name': 'other', 'browser_download_url': 'http://x/o'},
              {
                'name': 'engine-armv7-generic-debug.tar.xz',
                'browser_download_url': 'http://x/debug',
                'digest': 'sha256:def',
              },
              {
                'name': 'engine-armv7-generic-release.tar.xz',
                'browser_download_url': 'http://x/engine',
                'digest': digest,
              },
            ],
          }),
        )
        ..close();
    });
  });
  tearDown(() => server.close(force: true));

  Future<Download> engine(String revision) => engineFor(
    revision,
    api: Uri.parse('http://127.0.0.1:${server.port}/repo'),
  );
  Matcher failure(List<String> parts) => throwsA(
    isA<BuildError>().having(
      (e) => e.message,
      'message',
      allOf([for (final part in parts) contains(part)]),
    ),
  );

  test('the pinned engine is not looked up', () async {
    expect(await engine(engineRevision), same(engineDownload));
    expect(asked, isEmpty);
  });

  test('another engine comes with the checksum its release gives', () async {
    final download = await engine('abc123');
    expect(asked, ['/repo/releases/tags/engine%2Fabc123']);
    expect(download.url, Uri.parse('http://x/engine'));
    expect(download.sha256, 'abc');
  });

  test('a debug build uses the debug engine', () async {
    expect(
      await engineFor(engineRevision, debug: true),
      same(engineDebugDownload),
    );
    final download = await engineFor(
      'abc123',
      debug: true,
      api: Uri.parse('http://127.0.0.1:${server.port}/repo'),
    );
    expect(download.url, Uri.parse('http://x/debug'));
    expect(download.sha256, 'def');
    expect(download.name, isNot(engineDownload.name));
  });

  test('an engine that was never published is said so', () async {
    status = 404;
    await expectLater(engine('abc123'), failure(['abc123', 'No ARM engine']));
  });

  test('a lookup that fails gives the answer', () async {
    status = 403;
    await expectLater(engine('abc123'), failure(['403']));
  });

  test('an engine without a checksum is not used', () async {
    digest = null;
    await expectLater(engine('abc123'), failure(['checksum']));
  });

  final sdk = FlutterSdk(
    root: Directory.systemTemp,
    engineRevision: 'abc123',
    dartVersion: '3.9.0',
  );

  test('a failed build asks for a bug report', () async {
    await expectLater(
      reportingFailures(sdk, () async => throw BuildError('clang failed')),
      failure(['clang failed', bugReportUrl, 'abc123', '3.9.0']),
    );
    await expectLater(
      reportingFailures(sdk, () async => throw StateError('surprise')),
      failure(['surprise', bugReportUrl, 'engines_test.dart']),
    );
  });

  test('a build that works passes its result on', () async {
    expect(await reportingFailures(sdk, () async => 7), 7);
  });
}
