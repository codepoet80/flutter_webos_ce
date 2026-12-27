import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'errors.dart';
import 'ipk.dart';

const _manifest = 'flutter_assets/FontManifest.json';
const _faces = [
  ('Regular', <String, Object>{}),
  ('Italic', {'style': 'italic'}),
  ('Medium', {'weight': 500}),
  ('Bold', {'weight': 700}),
];

/// Where the engine looks for system fonts, and where in the app's folder it is
/// told to look instead. Text that names no font family is drawn from these
/// alone, so there has to be one, and then it is drawn like any other text
/// whose family is missing: in the app's Arial or its stand-in.
const _engineFonts = '/usr/share/fonts/';
const _appFonts = 'sysfonts/';

/// Returns [engine], the engine's library, changed to read its system fonts from
/// the app.
Uint8List useAppSystemFonts(Uint8List engine) {
  final from = latin1.encode('$_engineFonts\x00');
  final at = latin1.decode(engine).indexOf(latin1.decode(from));
  if (at < 0) {
    throw BuildError(
      'This Flutter engine does not look for fonts in $_engineFonts, so text '
      'that names no font would not show.',
    );
  }
  final to = Uint8List(from.length)..setAll(0, latin1.encode(_appFonts));
  return Uint8List.fromList(engine)..setAll(at, to);
}

/// Adds Roboto to a package whose app does not bundle it, and again as Arial.
/// webOS has no system fonts the engine can find: without these, text does not
/// show. Arial is one of the engine's fallbacks for a family it cannot find.
void addFallbackFont(Map<String, PackageFile> files, Directory materialFonts) {
  final manifest = files[_manifest];
  final families = manifest == null
      ? <Object?>[]
      : jsonDecode(utf8.decode(manifest.bytes)) as List<Object?>;
  final present = {for (final f in families) (f as Map)['family']};
  final missing = ['Roboto', 'Arial'].where((n) => !present.contains(n));
  for (final (face, _) in _faces) {
    final name = 'Roboto-$face.ttf';
    files['$_appFonts$name'] = PackageFile(
      File(p.join(materialFonts.path, name)).readAsBytesSync(),
    );
  }
  if (missing.isEmpty) return;
  final fonts = <Map<String, Object>>[];
  for (final (face, style) in _faces) {
    final name = 'Roboto-$face.ttf';
    files['flutter_assets/fonts/$name'] = PackageFile(
      File(p.join(materialFonts.path, name)).readAsBytesSync(),
    );
    fonts.add({'asset': 'fonts/$name', ...style});
  }
  families.addAll([
    for (final family in missing)
      {
        'family': family,
        'fonts': family == 'Arial' ? _standInArial(files, fonts) : fonts,
      },
  ]);
  files[_manifest] = PackageFile(
    Uint8List.fromList(utf8.encode(jsonEncode(families))),
  );
}

/// The device's own Arial, which a TouchPad has, ahead of Roboto's faces. Where
/// a link leads nowhere the engine passes over it. Medium is left to Roboto, so
/// that a device with Arial does not draw it beside Arial's other weights.
List<Map<String, Object>> _standInArial(
  Map<String, PackageFile> files,
  List<Map<String, Object>> roboto,
) {
  const device = [
    ('arial', <String, Object>{}),
    ('arialbd', <String, Object>{'weight': 700}),
  ];
  for (final (name, _) in device) {
    files['flutter_assets/fonts/device-$name.ttf'] = PackageFile.link(
      '$_engineFonts$name.ttf',
    );
  }
  return [
    for (final (name, style) in device)
      {'asset': 'fonts/device-$name.ttf', ...style},
    for (final face in roboto)
      if (face['weight'] != 500) face,
  ];
}
