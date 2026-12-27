import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:webos_bus/webos_bus.dart';

/// Keeps secrets in webOS's key manager, where webOS keeps its accounts'
/// passwords. The keys are the app's own: another app cannot fetch them.
///
/// A value has to fit in one message of the service bus, about 2 KB.
class FlutterSecureStorageWebOS extends FlutterSecureStoragePlatform {
  FlutterSecureStorageWebOS({WebOSBus? bus}) : _given = bus;

  static void registerWith() =>
      FlutterSecureStoragePlatform.instance = FlutterSecureStorageWebOS();

  static const _service = 'palm://com.palm.keymanager';
  static const _prefix = 'secure_storage:';

  /// The key manager cannot list its keys, so their names are kept in it too,
  /// over as many entries as they need.
  static const _index = 'secure_storage.index.';
  static const _indexSize = 1500;

  final WebOSBus? _given;
  late final WebOSBus _bus = _given ?? WebOSBus();

  /// One operation at a time: each may change the index.
  Future<void> _last = Future.value();

  Future<T> _inTurn<T>(Future<T> Function() operation) {
    final done = _last.then((_) => operation());
    _last = done.then((_) {}, onError: (_) {});
    return done;
  }

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) => _inTurn(() async {
    final names = await _names();
    await _store('$_prefix$key', value);
    if (names.add(key)) await _keepNames(names);
  });

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) => _inTurn(() => _fetch('$_prefix$key'));

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) => _inTurn(() => _has('$_prefix$key'));

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) => _inTurn(() async {
    await _remove('$_prefix$key');
    final names = await _names();
    if (names.remove(key)) await _keepNames(names);
  });

  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) =>
      _inTurn(
        () async => {
          for (final name in await _names())
            name: ?await _fetch('$_prefix$name'),
        },
      );

  @override
  Future<void> deleteAll({required Map<String, String> options}) =>
      _inTurn(() async {
        for (final name in await _names()) {
          await _remove('$_prefix$name');
        }
        await _keepNames({});
      });

  Future<Set<String>> _names() async {
    final kept = StringBuffer();
    for (var i = 0; ; i++) {
      final part = await _fetch('$_index$i');
      if (part == null) break;
      kept.write(part);
    }
    if (kept.isEmpty) return {};
    try {
      return {...(jsonDecode('$kept') as List).cast<String>()};
    } on FormatException {
      // Cut short while being written.
      return {};
    }
  }

  Future<void> _keepNames(Set<String> names) async {
    // ASCII, so that a part never splits a character.
    final all = names.isEmpty
        ? ''
        : jsonEncode([...names]).replaceAllMapped(
            RegExp(r'[^\x00-\x7f]'),
            (m) =>
                '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
          );
    var i = 0;
    for (var start = 0; start < all.length; start += _indexSize, i++) {
      final end = start + _indexSize;
      await _store(
        '$_index$i',
        all.substring(start, end < all.length ? end : all.length),
      );
    }
    while (await _has('$_index$i')) {
      await _remove('$_index${i++}');
    }
  }

  Future<void> _store(String name, String value) async {
    final key = {
      'keyname': name,
      'keydata': base64Encode(utf8.encode(value)),
      'type': 'ASCIIBLOB',
      // Without it the key can be used, but not fetched back.
      'nohide': true,
    };
    var answer = await _ask('store', key);
    // A key is not written over.
    if (answer['returnValue'] != true && await _has(name)) {
      await _remove(name);
      answer = await _ask('store', key);
    }
    if (answer['returnValue'] != true) throw _failed(answer);
  }

  Future<String?> _fetch(String name) async {
    final answer = await _ask('fetchKey', {'keyname': name});
    if (answer['returnValue'] == true) {
      return utf8.decode(base64Decode('${answer['keydata']}'));
    }
    if (await _has(name)) throw _failed(answer);
    return null;
  }

  Future<bool> _has(String name) async {
    final answer = await _ask('keyInfo', {'keyname': name});
    // A missing key is a bare refusal; anything said is a failure.
    if (answer['errorText'] != null) throw _failed(answer);
    return answer['returnValue'] == true;
  }

  Future<void> _remove(String name) async {
    final answer = await _ask('remove', {'keyname': name});
    if (answer['returnValue'] != true && await _has(name)) {
      throw _failed(answer);
    }
  }

  Future<Map<String, Object?>> _ask(
    String method,
    Map<String, Object?> arguments,
  ) async {
    try {
      return await _bus.call('$_service/$method', arguments);
    } on MissingPluginException {
      throw PlatformException(code: 'keymanager', message: 'No key manager');
    } on TimeoutException {
      throw PlatformException(code: 'keymanager', message: 'No answer');
    }
  }

  PlatformException _failed(Map<String, Object?> answer) => PlatformException(
    code: 'keymanager',
    message: '${answer['errorText'] ?? 'refused'}',
  );
}
