import 'dart:convert';
import 'dart:io';

import 'package:package_info_plus_platform_interface/package_info_data.dart';
import 'package:package_info_plus_platform_interface/package_info_platform_interface.dart';

/// Reads what the app is from the `appinfo.json` it was installed with, as
/// webOS's own apps do.
class PackageInfoWebOS extends PackageInfoPlatform {
  PackageInfoWebOS({File? appinfo})
    // The app is started in its own folder.
    : _appinfo = appinfo ?? File('appinfo.json');

  static void registerWith() =>
      PackageInfoPlatform.instance = PackageInfoWebOS();

  final File _appinfo;

  @override
  Future<PackageInfoData> getAll({String? baseUrl}) async {
    var info = const <String, Object?>{};
    try {
      final read = jsonDecode(await _appinfo.readAsString());
      if (read is Map<String, Object?>) info = read;
    } on IOException {
      // Not installed as a package: nothing to say.
    } on FormatException {
      // Not an appinfo.json.
    }
    String text(String key) => '${info[key] ?? ''}';
    return PackageInfoData(
      appName: text('title'),
      packageName: text('id'),
      version: text('version'),
      buildNumber: text('buildNumber'),
      buildSignature: '',
    );
  }
}
