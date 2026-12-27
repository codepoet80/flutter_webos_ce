import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webos_bus/webos_bus.dart';

const _channel = 'flutter_webos/bus';

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

/// The embedder's end: keeps what is asked, and answers when told to.
List<List<String>> _install() {
  final asked = <List<String>>[];
  _messenger.setMockMessageHandler(_channel, (message) async {
    asked.add(utf8.decode(Uint8List.sublistView(message!)).split('\n'));
    return ByteData(2);
  });
  addTearDown(() => _messenger.setMockMessageHandler(_channel, null));
  return asked;
}

Future<void> _reply(String id, Map<String, Object?> answer) =>
    _messenger.handlePlatformMessage(
      _channel,
      ByteData.sublistView(utf8.encode('$id\n${jsonEncode(answer)}')),
      null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a call gets its own answer', () async {
    final asked = _install();
    final answer = WebOSBus().call('palm://a/b', {'x': 1});
    await pumpEventQueue();
    expect(asked.single.sublist(1), ['0', 'palm://a/b', '{"x":1}']);

    await _reply(asked.single[0], {'returnValue': true});

    expect(await answer, {'returnValue': true});
  });

  // The channel has one listener, so everything that uses the bus shares it.
  test('a second user of the bus does not cut off the first', () async {
    final asked = _install();
    final heard = <Object?>[];
    final subscription = WebOSBus()
        .subscribe('palm://a/volume')
        .listen((answer) => heard.add(answer['volume']));
    addTearDown(subscription.cancel);
    await pumpEventQueue();

    final answer = WebOSBus().call('palm://a/open');
    await pumpEventQueue();
    expect(asked[0][0], isNot(asked[1][0]));
    await _reply(asked[1][0], {'returnValue': true});
    await _reply(asked[0][0], {'volume': 12});

    expect(await answer, {'returnValue': true});
    expect(heard, [12]);
  });

  test('without a bus, a call says nothing is there', () {
    expect(
      WebOSBus().call('palm://a/b'),
      throwsA(isA<MissingPluginException>()),
    );
  });
}
