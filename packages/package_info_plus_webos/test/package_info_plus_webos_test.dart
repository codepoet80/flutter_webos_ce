import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus_platform_interface/package_info_platform_interface.dart';
import 'package:package_info_plus_webos/package_info_plus_webos.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('info'));
  tearDown(() => root.deleteSync(recursive: true));

  Future<List<String>> read(String? appinfo) async {
    final file = File('${root.path}/appinfo.json');
    if (appinfo != null) file.writeAsStringSync(appinfo);
    final info = await PackageInfoWebOS(appinfo: file).getAll();
    return [info.appName, info.packageName, info.version, info.buildNumber];
  }

  test("the app's own appinfo.json says what it is", () async {
    expect(
      await read(
        '{"id":"com.example.app","title":"My App","version":"1.2.3",'
        '"buildNumber":"45"}',
      ),
      ['My App', 'com.example.app', '1.2.3', '45'],
    );
    expect(await read('{"id":"a.b","title":"A","version":"1.0.0"}'), [
      'A',
      'a.b',
      '1.0.0',
      '',
    ]);
  });

  test('without the file, everything is blank', () async {
    expect(await read(null), ['', '', '', '']);
    expect(await read('not json'), ['', '', '', '']);
  });

  test('registering makes it the one package_info_plus uses', () {
    PackageInfoWebOS.registerWith();
    expect(PackageInfoPlatform.instance, isA<PackageInfoWebOS>());
  });
}
