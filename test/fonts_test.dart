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
  Map<String, Object?> family(Map<String, PackageFile> files, String name) =>
      families(files)
          .cast<Map<String, Object?>>()
          .singleWhere((f) => f['family'] == name);
  Map<String, PackageFile> appWith(List<String> names) => {
    'flutter_assets/FontManifest.json': manifest([
      for (final name in names)
        {
          'family': name,
          'fonts': [
            {'asset': 'fonts/own-$name.ttf'},
          ],
        },
    ]),
  };

  // The engine falls back to Arial when the family asked for is missing.
  test('an app gets Roboto, under its own name and as Arial', () {
    final files = appWith(['MaterialIcons']);
    addFallbackFont(files, fonts);
    expect(families(files).length, 3);
    for (final name in ['Roboto', 'Arial']) {
      final faces = (family(files, name)['fonts']! as List)
          .cast<Map<String, Object?>>();
      expect(faces.length, 4);
      for (final face in faces) {
        expect(files, contains('flutter_assets/${face['asset']}'));
      }
    }
  });

  test("an app's own Roboto is kept, and Arial is still added", () {
    final files = appWith(['Roboto']);
    addFallbackFont(files, fonts);
    expect((family(files, 'Roboto')['fonts']! as List).single, {
      'asset': 'fonts/own-Roboto.ttf',
    });
    expect((family(files, 'Arial')['fonts']! as List).length, 4);
  });

  test("an app's own Roboto and Arial are left alone", () {
    final files = appWith(['Roboto', 'Arial']);
    final before = files.values.single.bytes;
    addFallbackFont(files, fonts);
    expect(files.keys, ['flutter_assets/FontManifest.json']);
    expect(files.values.single.bytes, before);
  });
}
