import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:url_launcher_webos/url_launcher_webos.dart';
import 'package:webos_bus/webos_bus.dart';

class _Bus implements WebOSBus {
  final asked = <(String, Map<String, Object?>)>[];
  Map<String, Object?>? answer = {'returnValue': true};

  @override
  Future<Map<String, Object?>> call(
    String uri, [
    Map<String, Object?> arguments = const {},
  ]) async {
    asked.add((uri, arguments));
    return answer ?? (throw MissingPluginException('none'));
  }

  @override
  Stream<Map<String, Object?>> subscribe(
    String uri, [
    Map<String, Object?> arguments = const {},
  ]) => const Stream.empty();
}

void main() {
  const options = LaunchOptions();
  late _Bus bus;
  late UrlLauncherWebOS launcher;
  setUp(() => launcher = UrlLauncherWebOS(bus: bus = _Bus()));

  test("a link is opened by webOS's application manager", () async {
    expect(await launcher.launchUrl('https://example.com/a', options), isTrue);
    expect(bus.asked.single.$1, 'palm://com.palm.applicationManager/open');
    expect(bus.asked.single.$2, {'target': 'https://example.com/a'});
  });

  test('mail and telephone links are too, and other kinds are not', () async {
    expect(await launcher.canLaunch('mailto:a@example.com'), isTrue);
    expect(await launcher.canLaunch('tel:123'), isTrue);
    expect(await launcher.canLaunch('file:///etc/passwd'), isFalse);
    expect(await launcher.launchUrl('spotify:track', options), isFalse);
    expect(bus.asked, isEmpty);
  });

  test('a refusal, or no bus, is not a success', () async {
    bus.answer = {'returnValue': false};
    expect(await launcher.launchUrl('https://example.com', options), isFalse);
    bus.answer = null;
    expect(await launcher.launchUrl('https://example.com', options), isFalse);
  });

  test('registering makes it the one url_launcher uses', () {
    UrlLauncherWebOS.registerWith();
    expect(UrlLauncherPlatform.instance, isA<UrlLauncherWebOS>());
  });
}
