import 'dart:async';

import 'package:flutter/services.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:webos_bus/webos_bus.dart';

/// Opens links with webOS's application manager, in whatever app the device
/// has for them.
class UrlLauncherWebOS extends UrlLauncherPlatform {
  UrlLauncherWebOS({WebOSBus? bus}) : _given = bus;

  static void registerWith() =>
      UrlLauncherPlatform.instance = UrlLauncherWebOS();

  static const _schemes = {'http', 'https', 'mailto', 'tel'};

  final WebOSBus? _given;

  // Not until first used: registering happens before the app has a binding.
  late final WebOSBus _bus = _given ?? WebOSBus();

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async =>
      _schemes.contains(Uri.tryParse(url)?.scheme);

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async =>
      mode == PreferredLaunchMode.platformDefault ||
      mode == PreferredLaunchMode.externalApplication;

  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => false;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) => _open(url);

  @override
  Future<bool> launch(
    String url, {
    required bool useSafariVC,
    required bool useWebView,
    required bool enableJavaScript,
    required bool enableDomStorage,
    required bool universalLinksOnly,
    required Map<String, String> headers,
    String? webOnlyWindowName,
  }) => _open(url);

  Future<bool> _open(String url) async {
    if (!await canLaunch(url)) return false;
    try {
      final answer = await _bus.call(
        'palm://com.palm.applicationManager/open',
        {'target': url},
      );
      return answer['returnValue'] == true;
    } on MissingPluginException {
      return false;
    } on TimeoutException {
      return false;
    }
  }
}
