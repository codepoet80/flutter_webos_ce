import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webos_ce/src/fonts.dart';
import 'package:flutter_webos_ce/src/ipk.dart';
import 'package:test/test.dart';

void main() {
  late Directory fonts;
  setUp(() {
    fonts = Directory.systemTemp.createTempSync('fonts');
    for (final name in ['Regular', 'Italic', 'Medium', 'Bold']) {
      File('${fonts.path}/Roboto-$name.ttf').writeAsStringSync(name);
    }
  });
  tearDown(() => fonts.deleteSync(recursive: true));

  PackageFile manifest(Object json) =>
      PackageFile(Uint8List.fromList(utf8.encode(jsonEncode(json))));
  List<Object?> families(Map<String, PackageFile> files) =>
      jsonDecode(utf8.decode(files['flutter_assets/FontManifest.json']!.bytes))
          as List<Object?>;
  const icons = {
    'family': 'MaterialIcons',
    'fonts': [
      {'asset': 'fonts/MaterialIcons-Regular.otf'},
    ],
  };

  test('an app without Roboto gets it, beside its own fonts', () {
    final files = {
      'flutter_assets/FontManifest.json': manifest([icons]),
    };
    addFallbackFont(files, fonts);
    expect(families(files).first, icons);
    final roboto = families(files).last as Map<String, Object?>;
    expect(roboto['family'], 'Roboto');
    for (final font
        in (roboto['fonts']! as List).cast<Map<String, Object?>>()) {
      expect(files, contains('flutter_assets/${font['asset']}'));
    }
    expect((roboto['fonts']! as List).length, 4);
  });

  test("an app's own Roboto is left alone", () {
    final own = [
      {
        'family': 'Roboto',
        'fonts': [
          {'asset': 'fonts/mine.ttf'},
        ],
      },
    ];
    final files = {'flutter_assets/FontManifest.json': manifest(own)};
    addFallbackFont(files, fonts);
    expect(families(files), own);
    expect(files.keys, ['flutter_assets/FontManifest.json']);
  });
}
