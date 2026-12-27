import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_secure_storage_webos/flutter_secure_storage_webos.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webos_bus/webos_bus.dart';

/// webOS's key manager, answering as a TouchPad does.
class _KeyManager implements WebOSBus {
  final keys = <String, Map<String, Object?>>{};
  bool broken = false;
  bool missing = false;

  @override
  Future<Map<String, Object?>> call(
    String uri, [
    Map<String, Object?> arguments = const {},
  ]) async {
    if (missing) throw MissingPluginException('none');
    const no = {'returnValue': false};
    if (broken) return {...no, 'errorText': 'the store is shut'};
    final name = arguments['keyname']! as String;
    // Replies longer than this do not reach an app.
    expect(jsonEncode(arguments).length, lessThan(3500));
    switch (uri.split('/').last) {
      case 'store':
        if (keys.containsKey(name)) return {...no, 'errorText': 'key exists'};
        keys[name] = arguments;
        return {'returnValue': true};
      case 'fetchKey':
        final key = keys[name];
        if (key == null || key['nohide'] != true) return no;
        return {'returnValue': true, 'keydata': key['keydata']};
      case 'keyInfo':
        return {'returnValue': keys.containsKey(name)};
      case 'remove':
        return {'returnValue': keys.remove(name) != null};
    }
    throw StateError(uri);
  }

  @override
  Stream<Map<String, Object?>> subscribe(
    String uri, [
    Map<String, Object?> arguments = const {},
  ]) => const Stream.empty();
}

void main() {
  const options = <String, String>{};
  late _KeyManager keys;
  late FlutterSecureStorageWebOS storage;
  setUp(() => storage = FlutterSecureStorageWebOS(bus: keys = _KeyManager()));

  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value, options: options);
  Future<String?> read(String key) => storage.read(key: key, options: options);

  test('what is written is read back, and can be replaced', () async {
    expect(await read('token'), isNull);
    await write('token', 'pässword');
    expect(await read('token'), 'pässword');
    await write('token', 'another');
    expect(await read('token'), 'another');
    expect(await storage.containsKey(key: 'token', options: options), isTrue);
  });

  test('a deleted key is gone, and deleting none is no error', () async {
    await write('token', 'a');
    await storage.delete(key: 'token', options: options);
    await storage.delete(key: 'token', options: options);
    expect(await read('token'), isNull);
    expect(await storage.readAll(options: options), isEmpty);
  });

  test('all of many keys can be read and deleted', () async {
    final written = {
      for (var i = 0; i < 90; i++) 'a long name for server number $i': '$i',
    };
    await Future.wait([
      for (final MapEntry(:key, :value) in written.entries) write(key, value),
    ]);
    expect(await storage.readAll(options: options), written);
    await storage.deleteAll(options: options);
    expect(keys.keys, isEmpty);
  });

  test('a failing store, or none, says so', () async {
    keys.broken = true;
    await expectLater(write('a', 'b'), throwsA(isA<PlatformException>()));
    keys
      ..broken = false
      ..missing = true;
    await expectLater(read('a'), throwsA(isA<PlatformException>()));
  });

  test('registering makes it the one flutter_secure_storage uses', () {
    FlutterSecureStorageWebOS.registerWith();
    expect(
      FlutterSecureStoragePlatform.instance,
      isA<FlutterSecureStorageWebOS>(),
    );
  });
}
