import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import 'config.dart';
import 'notifier.dart';

class PackageFile {
  PackageFile(this.bytes, {this.executable = false}) : link = null;

  /// A symbolic link to [link], a path on the device.
  PackageFile.link(String this.link) : bytes = Uint8List(0), executable = false;

  final Uint8List bytes;
  final bool executable;
  final String? link;
}

/// An `.ipk`: an `ar` of the version, the control file and the files to install.
/// [appFiles] are keyed by their path inside the app's folder.
Uint8List buildIpk({
  required ProjectConfig config,
  required Map<String, PackageFile> appFiles,
}) {
  final app = 'usr/palm/applications/${config.id}';
  PackageFile text(String s) => PackageFile(utf8.encode(s));
  final data = <String, PackageFile>{
    for (final MapEntry(:key, :value) in appFiles.entries) '$app/$key': value,
    '$app/appinfo.json': text(
      jsonEncode({
        'id': config.id,
        'title': config.title,
        'version': config.version,
        // Not webOS's: package_info_plus_webos reads it.
        if (config.buildNumber.isNotEmpty) 'buildNumber': config.buildNumber,
        'vendor': config.vendor,
        'type': 'pdk',
        'main': 'launcher',
        'icon': 'icon.png',
        if (appFiles.containsKey('splashicon.png'))
          'splashicon': 'splashicon.png',
        'uiRevision': 2,
        'requiredMemory': config.requiredMemory,
      }),
    ),
    'usr/palm/packages/${config.id}/packageinfo.json': text(
      jsonEncode({
        'package_format_version': 2,
        'id': config.id,
        'app': config.id,
        'loc_name': config.title,
        'vendor': config.vendor,
        'version': config.version,
      }),
    ),
  };
  final icon = appFiles['icon.png'];
  // webOS apps of the other kind that this one needs: a JavaScript page posts
  // banners, and stands in Accounts where a sign-in form would.
  final helper = '${config.id}.notify';
  if (config.notifications || config.accounts) {
    final folder = 'usr/palm/applications/$helper';
    data['$folder/appinfo.json'] = text(
      jsonEncode({
        'id': helper,
        'title': '${config.title} helper',
        'version': config.version,
        'vendor': config.vendor,
        'type': 'web',
        'main': 'index.html',
        'icon': 'icon.png',
        'noWindow': true,
        'visible': false,
      }),
    );
    data['$folder/index.html'] = text(notifierPage(config.id));
    if (config.accounts) {
      data['$folder/account.html'] = text(accountPage(config.title));
    }
    if (icon != null) data['$folder/icon.png'] = icon;
  }
  if (config.accounts) {
    final folder = 'usr/palm/accounts/${config.id}';
    // One file for the plain type and one for each kind of account.
    final kinds = [
      (suffix: '', name: config.title, pictures: 'account'),
      for (final type in config.accountTypes)
        (
          suffix: '.${type.key}',
          name: type.name,
          pictures: 'account-${type.key}',
        ),
    ];
    for (final (:suffix, :name, :pictures) in kinds) {
      // Accounts draws these at their own size: 32 and 48 pixels.
      final sizes = <String, String>{};
      for (final size in const [32, 48]) {
        final picture = [
          '$pictures-$size.png',
          'account-$size.png',
          'icon.png',
        ].where(appFiles.containsKey).firstOrNull;
        if (picture != null) {
          data['$folder/$picture'] = appFiles[picture]!;
          sizes['loc_${size}x$size'] = picture;
        }
      }
      data['$folder/${config.id}$suffix.json'] = text(
        jsonEncode({
          'templateId': '${config.id}.account$suffix',
          'loc_name': name,
          if (sizes.isNotEmpty) 'icon': sizes,
          'validator': {
            'customUI': {'appId': helper, 'name': 'account.html'},
          },
          // Accounts lists these by name under "Use account with". Nothing
          // is synced, so there is nothing to turn off.
          'capabilityProviders': [
            {
              'capability': config.title,
              'id': '${config.id}.use',
              'alwaysOn': true,
            },
          ],
          if (config.accountCategory case final category?)
            'capabilities': [category],
          'readPermissions': [config.id],
          'writePermissions': [config.id],
        }),
      );
    }
  }
  final installed = data.values.fold(0, (sum, f) => sum + f.bytes.length);
  final control = text(
    'Package: ${config.id}\n'
    'Version: ${config.version}\n'
    'Section: misc\n'
    'Priority: optional\n'
    'Architecture: armv7\n'
    'Installed-Size: ${installed ~/ 1024 + 1}\n'
    'Maintainer: ${config.vendor}\n'
    'Description: ${config.title}\n'
    'webOS-Package-Format-Version: 2\n'
    'webOS-Packager-Version: x.y.x\n',
  );

  final out = BytesBuilder()..add(ascii.encode('!<arch>\n'));
  void member(String name, Uint8List bytes) {
    out.add(
      ascii.encode(
        '${name.padRight(16)}${'0'.padRight(12)}'
        '${'0'.padRight(6)}${'0'.padRight(6)}${'100644'.padRight(8)}'
        '${'${bytes.length}'.padRight(10)}`\n',
      ),
    );
    out.add(bytes);
    if (bytes.length.isOdd) out.addByte(10);
  }

  member('debian-binary', utf8.encode('2.0\n'));
  member('control.tar.gz', _tarGz({'control': control}));
  member('data.tar.gz', _tarGz(data));
  return out.takeBytes();
}

Uint8List _tarGz(Map<String, PackageFile> files) {
  final archive = Archive();
  final folders = <String>{};
  for (final path in files.keys.toList()..sort()) {
    var folder = '';
    for (final part in p.posix.split(p.posix.dirname(path))) {
      if (part == '.') continue;
      folder = '$folder$part/';
      if (folders.add(folder)) {
        archive.add(ArchiveFile.directory('./$folder')..mode = 0x1ed);
      }
    }
    final file = files[path]!;
    archive.add(
      file.link == null
          ? (ArchiveFile.bytes('./$path', file.bytes)
              ..mode = file.executable ? 0x1ed : 0x1a4)
          : ArchiveFile.symlink('./$path', file.link!),
    );
  }
  return Uint8List.fromList(
    GZipEncoder().encodeBytes(TarEncoder().encodeBytes(archive)),
  );
}
