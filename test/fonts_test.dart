import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_webos_ce/src/errors.dart';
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
      families(
        files,
      ).cast<Map<String, Object?>>().singleWhere((f) => f['family'] == name);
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
    for (final (name, count) in [('Roboto', 4), ('Arial', 5)]) {
      final faces = (family(files, name)['fonts']! as List)
          .cast<Map<String, Object?>>();
      expect(faces.length, count);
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
    expect((family(files, 'Arial')['fonts']! as List).length, 5);
  });

  test("an app's own Roboto and Arial are left alone", () {
    final files = appWith(['Roboto', 'Arial']);
    final before = files.values.single.bytes;
    addFallbackFont(files, fonts);
    expect(files['flutter_assets/FontManifest.json']!.bytes, before);
    expect(files.keys.where((k) => k.startsWith('flutter_assets/')), [
      'flutter_assets/FontManifest.json',
    ]);
  });

  // Text that names no family only finds the engine's system fonts.
  test("Roboto is among the system fonts, whatever the app bundles", () {
    final files = appWith(['Roboto', 'Arial']);
    addFallbackFont(files, fonts);
    expect(files.keys.where((k) => k.startsWith('sysfonts/')), [
      'sysfonts/Roboto-Regular.ttf',
      'sysfonts/Roboto-Italic.ttf',
      'sysfonts/Roboto-Medium.ttf',
      'sysfonts/Roboto-Bold.ttf',
    ]);
  });

  // A link that leads nowhere is passed over, and Roboto's face stands in.
  test("the device's Arial comes before Roboto in the stand-in", () {
    final files = appWith(['MaterialIcons']);
    addFallbackFont(files, fonts);
    expect((family(files, 'Arial')['fonts']! as List).take(3), [
      {'asset': 'fonts/device-arial.ttf'},
      {'asset': 'fonts/device-arialbd.ttf', 'weight': 700},
      {'asset': 'fonts/Roboto-Regular.ttf'},
    ]);
    for (final name in ['arial', 'arialbd']) {
      expect(
        files['flutter_assets/fonts/device-$name.ttf']!.link,
        '/usr/share/fonts/$name.ttf',
      );
    }
    expect((family(files, 'Roboto')['fonts']! as List).length, 4);
  });

  test('the engine is told to look for system fonts in the app', () {
    final engine = latin1.encode('a\x00/usr/share/fonts/\x00b');
    expect(
      latin1.decode(useAppSystemFonts(engine)),
      'a\x00sysfonts/\x00\x00\x00\x00\x00\x00\x00\x00\x00b',
    );
  });

  test('an engine without the system font folder is reported', () {
    expect(
      () => useAppSystemFonts(latin1.encode('another engine')),
      throwsA(isA<BuildError>()),
    );
  });
}
