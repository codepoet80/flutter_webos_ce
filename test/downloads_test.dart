import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_webos_ce/src/downloads.dart';
import 'package:flutter_webos_ce/src/errors.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late HttpServer server;
  var requests = 0;
  setUp(() async {
    root = Directory.systemTemp.createTempSync('cache');
    requests = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) {
      requests++;
      if (r.uri.path == '/missing') r.response.statusCode = 404;
      r.response
        ..write('hello')
        ..close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    root.deleteSync(recursive: true);
  });

  Download file(String path, {String? hash}) => Download(
    name: 'f',
    url: Uri.parse('http://127.0.0.1:${server.port}/$path'),
    sha256: hash ?? sha256.convert(utf8.encode('hello')).toString(),
  );
  Cache cache({bool yes = true}) => Cache(root, confirm: (_) => yes);
  List<File> left() =>
      root.listSync(recursive: true).whereType<File>().toList();

  test('a good file is kept and not fetched again', () async {
    final first = await cache().fetch([file('a')]);
    expect(first['f']!.readAsStringSync(), 'hello');
    await cache(yes: false).fetch([file('a')]);
    expect(requests, 1);
  });

  test('two builds fetching the same file do not collide', () async {
    final got = await Future.wait([
      cache().fetch([file('a')]),
      cache().fetch([file('a')]),
    ]);
    expect(got.map((files) => files['f']!.readAsStringSync()), [
      'hello',
      'hello',
    ]);
    expect(left(), hasLength(1));
  });

  test('a damaged download is rejected and not left behind', () async {
    await expectLater(
      cache().fetch([file('a', hash: '0' * 64)]),
      throwsA(isA<BuildError>()),
    );
    expect(left(), isEmpty);
  });

  test('a server error is reported', () async {
    await expectLater(
      cache().fetch([file('missing')]),
      throwsA(isA<BuildError>()),
    );
    expect(left(), isEmpty);
  });

  test('nothing is requested when declined', () async {
    await expectLater(
      cache(yes: false).fetch([file('a')]),
      throwsA(isA<BuildError>()),
    );
    expect(requests, 0);
  });

  test('without a terminal the answer is no unless --yes', () {
    final list = [file('a')];
    bool ask({bool yes = false, bool terminal = true, String answer = ''}) =>
        confirmDownloads(
          list,
          assumeYes: yes,
          hasTerminal: terminal,
          readLine: () => answer,
          out: StringBuffer(),
        );
    expect(ask(terminal: false, answer: 'y'), isFalse);
    expect(ask(terminal: false, yes: true), isTrue);
    expect(ask(answer: 'y'), isTrue);
    expect(ask(answer: ''), isFalse);
  });
}
