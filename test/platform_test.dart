import 'dart:convert';

import 'package:test/test.dart';

import 'c_program.dart';

void main() {
  String c(String s) => jsonEncode(s).replaceAll(r'\u', r'\\u');

  Future<List<String>> run(List<String> messages) async {
    final calls = [
      for (final m in messages)
        '{ const char *m = ${c(m)}; const char *r = platform_receive(m, strlen(m)); '
            'printf("%s %u\\n", r ? r : "-", platform_orientations()); }',
    ].join('\n');
    final out = await runC(
      '#include <stdio.h>\n#include <string.h>\n#include "platform.h"\n'
          'int main(void) {\n$calls\nreturn 0; }\n',
      ['native/host/platform.c', 'native/host/json.c'],
      'native/host',
    );
    return const LineSplitter().convert(out);
  }

  String call(String method, [Object? args]) =>
      jsonEncode({'method': method, 'args': args});

  test('what is copied can be pasted', () async {
    const text = 'a "quote"\nand \\ é 🎵';
    final out = await run([
      call('Clipboard.getData', 'text/plain'),
      call('Clipboard.hasStrings', 'text/plain'),
      call('Clipboard.setData', {'text': text}),
      call('Clipboard.hasStrings', 'text/plain'),
      call('Clipboard.getData', 'text/plain'),
    ]);
    expect(out[0], '[null] 0');
    expect(out[1], '[{"value":false}] 0');
    expect(out[2], '[null] 0');
    expect(out[3], '[{"value":true}] 0');
    final pasted = jsonDecode(out[4].substring(0, out[4].lastIndexOf(' ')));
    expect(pasted, [
      {'text': text},
    ]);
  });

  test('the orientations an app asks for are kept', () async {
    final out = await run([
      call('SystemChrome.setPreferredOrientations', [
        'DeviceOrientation.portraitUp',
        'DeviceOrientation.landscapeRight',
      ]),
      call('SystemChrome.setPreferredOrientations', <String>[]),
      call('HapticFeedback.vibrate'),
    ]);
    expect(out, ['[null] 9', '[null] 0', '- 0']);
  });
}
