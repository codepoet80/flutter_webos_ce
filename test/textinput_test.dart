import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The host's text input, compiled for this computer and driven by lines:
/// `m <message from the framework>` or `k <sym> <unicode>`.
void main() {
  late Directory work;
  setUpAll(() async {
    work = Directory.systemTemp.createTempSync('textinput');
    File('${work.path}/test.c').writeAsStringSync(r'''
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "textinput.h"

static void send(const char *message, size_t length) { printf("%.*s\n", (int)length, message); }

int main(void) {
  static char line[8192];
  while (fgets(line, sizeof line, stdin)) {
    line[strcspn(line, "\n")] = 0;
    if (line[0] == 'm') {
      int shown = textinput_receive(line + 2, strlen(line + 2));
      if (shown >= 0) printf("keyboard %d\n", shown);
    } else {
      int sym, unicode;
      sscanf(line + 2, "%d %d", &sym, &unicode);
      textinput_key(sym, unicode, send);
    }
    fflush(stdout);
  }
  return 0;
}
''');
    final compiled = await Process.run('cc', [
      '-Wall',
      '-Werror',
      '-Inative/host',
      '${work.path}/test.c',
      'native/host/textinput.c',
      'native/host/json.c',
      '-o',
      '${work.path}/test',
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
  });
  tearDownAll(() => work.deleteSync(recursive: true));

  Future<List<String>> run(List<String> lines) async {
    final process = await Process.start('${work.path}/test', []);
    process.stdin.add(utf8.encode('${lines.join('\n')}\n'));
    await process.stdin.close();
    final out = await process.stdout.transform(utf8.decoder).join();
    expect(await process.exitCode, 0);
    return const LineSplitter().convert(out);
  }

  String message(String method, [Object? args]) =>
      'm ${jsonEncode({'method': method, 'args': args})}';

  String client(int id, {String action = 'done', String type = 'text'}) =>
      message('TextInput.setClient', [
        id,
        {
          'inputType': {'name': 'TextInputType.$type', 'signed': null},
          'inputAction': 'TextInputAction.$action',
          'autofill': {'uniqueIdentifier': '}"{'},
        },
      ]);

  String editing(String text, int base, [int? extent]) =>
      message('TextInput.setEditingState', {
        'text': text,
        'selectionBase': base,
        'selectionExtent': extent ?? base,
        'composingBase': -1,
        'composingExtent': -1,
      });

  String key(int unicode, [int sym = 0]) => 'k $sym $unicode';
  String type(String c) => key(c.codeUnitAt(0));
  final backspace = key(8, 8), delete = key(127, 127), enter = key(13, 13);
  final left = key(0, 276), right = key(0, 275);

  /// The text and selection last reported to client [id].
  (String, int, int) state(List<String> out, {int id = 1}) {
    final sent = jsonDecode(out.last) as Map;
    expect(sent['method'], 'TextInputClient.updateEditingState');
    final [client, value as Map] = sent['args'] as List;
    expect(client, id);
    expect(value['composingBase'], -1);
    return (value['text'], value['selectionBase'], value['selectionExtent']);
  }

  test('asks for the keyboard and lets it go', () async {
    expect(
      await run([
        client(1),
        message('TextInput.show'),
        message('TextInput.hide'),
        message('TextInput.show'),
        message('TextInput.clearClient'),
        message('TextInput.setStyle', {'fontSize': 14}),
      ]),
      ['keyboard 1', 'keyboard 0', 'keyboard 1', 'keyboard 0'],
    );
  });

  test('types where the cursor is, over what is selected', () async {
    expect(state(await run([client(1), type('a'), type('b')])), ('ab', 2, 2));
    expect(state(await run([client(1), editing('hello', 1, 4), type('a')])), (
      'hao',
      2,
      2,
    ));
    expect(state(await run([client(1), editing('ab', -1), type('c')])), (
      'abc',
      3,
      3,
    ));
  });

  test('keeps quotes, accents and emoji whole', () async {
    final out = await run([
      client(1),
      editing('a"\\\né', 5),
      key(0x1F600),
      key('é'.codeUnitAt(0)),
    ]);
    expect(state(out), ('a"\\\né😀é', 8, 8));
    expect(state(await run([client(1), editing('x😀', 3), backspace])), (
      'x',
      1,
      1,
    ));
    expect(state(await run([client(1), editing('😀x', 0), delete])), (
      'x',
      0,
      0,
    ));
  });

  test('joins a character that comes as two keys', () async {
    final out = await run([client(1), key(0xD83D), key(0xDE00)]);
    expect(out, hasLength(1));
    expect(state(out), ('😀', 2, 2));
  });

  test('deletes and moves', () async {
    expect(state(await run([client(1), editing('abc', 2), backspace])), (
      'ac',
      1,
      1,
    ));
    expect(state(await run([client(1), editing('abc', 3, 1), delete])), (
      'a',
      1,
      1,
    ));
    expect(state(await run([client(1), editing('a😀', 3), left])), (
      'a😀',
      1,
      1,
    ));
    expect(state(await run([client(1), editing('a😀', 1), right])), (
      'a😀',
      3,
      3,
    ));
    expect(await run([client(1), backspace]), [anything]);
  });

  test('enter performs the field\'s action', () async {
    final out = await run([client(7, action: 'search'), enter]);
    expect(jsonDecode(out.single), {
      'method': 'TextInputClient.performAction',
      'args': [7, 'TextInputAction.search'],
    });
  });

  test('enter adds a line to a field of several', () async {
    final out = await run([
      client(1, action: 'newline', type: 'multiline'),
      type('a'),
      enter,
    ]);
    expect(out, hasLength(3));
    expect(state(out.sublist(0, 2)), ('a\n', 2, 2));
    expect(out.last, contains('TextInputAction.newline'));
  });

  test('keys with no field are ignored', () async {
    expect(await run([type('a'), enter]), isEmpty);
    expect(
      await run([client(1), message('TextInput.clearClient'), type('a')]),
      ['keyboard 0'],
    );
  });

  test(
    'the keyboard is taken to be 50 mm tall, at most half the screen',
    () async {
      final work = Directory.systemTemp.createTempSync('keyboard');
      addTearDown(() => work.deleteSync(recursive: true));
      File('${work.path}/test.c').writeAsStringSync(r"""
#include <stdio.h>
#include "textinput.h"
int main(void) {
  // A TouchPad, the same upright, a denser screen, a small one, and no density.
  printf("%d %d %d %d %d\n", keyboard_height(768, 132), keyboard_height(1024, 132),
         keyboard_height(800, 200), keyboard_height(400, 260), keyboard_height(768, 0));
  return 0;
}
""");
      final compiled = await Process.run('cc', [
        '-Inative/host',
        '${work.path}/test.c',
        'native/host/textinput.c',
        'native/host/json.c',
        '-o',
        '${work.path}/test',
      ]);
      expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
      final ran = await Process.run('${work.path}/test', []);
      expect(ran.stdout, '259 259 393 200 259\n');
    },
  );
}
