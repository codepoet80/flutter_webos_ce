import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'ipk.dart';

const _manifest = 'flutter_assets/FontManifest.json';
const _faces = [
  ('Regular', <String, Object>{}),
  ('Italic', {'style': 'italic'}),
  ('Medium', {'weight': 500}),
  ('Bold', {'weight': 700}),
];

/// Adds Roboto to a package whose app does not bundle it. webOS has no system
/// fonts the engine can find, so without one text does not show.
void addFallbackFont(Map<String, PackageFile> files, Directory materialFonts) {
  final manifest = files[_manifest];
  final families = manifest == null
      ? <Object?>[]
      : jsonDecode(utf8.decode(manifest.bytes)) as List<Object?>;
  if (families.any((f) => (f as Map)['family'] == 'Roboto')) return;
  final fonts = <Map<String, Object>>[];
  for (final (face, style) in _faces) {
    final name = 'Roboto-$face.ttf';
    files['flutter_assets/fonts/$name'] = PackageFile(
      File(p.join(materialFonts.path, name)).readAsBytesSync(),
    );
    fonts.add({'asset': 'fonts/$name', ...style});
  }
  families.add({'family': 'Roboto', 'fonts': fonts});
  files[_manifest] = PackageFile(
    Uint8List.fromList(utf8.encode(jsonEncode(families))),
  );
}
