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
    for (final family in missing) {'family': family, 'fonts': fonts},
  ]);
  files[_manifest] = PackageFile(
    Uint8List.fromList(utf8.encode(jsonEncode(families))),
  );
}
