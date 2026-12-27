import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'errors.dart';

/// A kind of account with a name and pictures of its own, such as one for
/// each service an app signs in to.
class AccountType {
  const AccountType({
    required this.key,
    required this.name,
    this.iconSmall,
    this.icon,
  });

  /// Ends the type's templateId, `<id>.account.<key>`.
  final String key;
  final String name;

  /// 32 and 48 pixels square.
  final File? iconSmall, icon;
}

/// What a package is called, from pubspec.yaml and flutter_webos_ce.yaml.
class ProjectConfig {
  ProjectConfig({
    required this.id,
    required this.title,
    required this.version,
    this.buildNumber = '',
    required this.vendor,
    required this.packageName,
    this.icon,
    this.splashIcon,
    this.requiredMemory = 192,
    this.skipNative = const {},
    this.softwareRenderer = false,
    this.notifications = false,
    this.accounts = false,
    this.accountIconSmall,
    this.accountIcon,
    this.accountCategory,
    this.accountTypes = const [],
  });

  final String id, title, version, vendor, packageName;
  final File? icon;

  /// What follows `+` in pubspec.yaml's version, or nothing.
  final String buildNumber;

  /// The larger picture shown while the app starts.
  final File? splashIcon;
  final int requiredMemory;

  /// Whether to draw without the GPU, for a device where it freezes.
  final bool softwareRenderer;

  /// Whether the package carries the app that posts its banners.
  final bool notifications;

  /// Whether the package carries an account type, so that the app's sign-ins
  /// can be listed in webOS's Accounts app.
  final bool accounts;

  /// The account type's pictures, 32 and 48 pixels square. Without them the
  /// app's icon is used, which Accounts does not scale.
  final File? accountIconSmall, accountIcon;

  /// The capability webOS's Accounts app groups the account types under, and
  /// writes below their names, such as `Music`.
  final String? accountCategory;

  /// Kinds of account beside the plain one, `<id>.account`.
  final List<AccountType> accountTypes;

  /// Packages whose build scripts are not run.
  final Set<String> skipNative;

  static final _id = RegExp(r'^[a-z0-9][a-z0-9-]*(\.[a-z0-9][a-z0-9-]*)+$');
  static final _version = RegExp(r'^\d+\.\d+\.\d+$');

  static ProjectConfig load(Directory project) {
    final pubspec = _read(project, 'pubspec.yaml');
    if (pubspec == null || pubspec['name'] == null) {
      throw BuildError(
        'No pubspec.yaml with a name in ${project.path}. '
        'Run this in a Flutter project.',
      );
    }
    final settings = _read(project, 'flutter_webos_ce.yaml') ?? const {};
    final name = '${pubspec['name']}';
    final id =
        '${settings['id'] ?? 'com.example.${name.replaceAll('_', '-')}'}';
    if (!_id.hasMatch(id)) {
      throw BuildError(
        '"$id" is not a webOS app ID. Use lowercase words '
        'joined by dots, such as com.example.my-app.',
      );
    }
    final version =
        '${settings['version'] ?? '${pubspec['version'] ?? '1.0.0'}'.split(RegExp(r'[+-]')).first}';
    if (!_version.hasMatch(version)) {
      throw BuildError(
        '"$version" is not a webOS version. Use three numbers, such as 1.0.0.',
      );
    }
    final build = '${pubspec['version'] ?? ''}'.split('+');
    File? image(String key) {
      final path = settings[key];
      if (path == null) return null;
      final file = File(p.join(project.path, '$path'));
      if (!file.existsSync()) {
        throw BuildError('The icon $path does not exist.');
      }
      return file;
    }

    final memory = settings['required_memory'] ?? 192;
    if (memory is! int) {
      throw BuildError('required_memory must be a whole number.');
    }
    final skip = settings['skip_native'] ?? const <Object?>[];
    if (skip is! List) {
      throw BuildError('skip_native must be a list of package names.');
    }
    // Each is one line of the package's control file.
    String line(String key, String fallback) {
      final value = '${settings[key] ?? fallback}';
      if (value.contains(RegExp(r'[\r\n]'))) {
        throw BuildError('$key must be one line.');
      }
      return value;
    }

    final renderer = settings['renderer'] ?? 'gpu';
    if (renderer != 'gpu' && renderer != 'software') {
      throw BuildError('renderer must be gpu or software.');
    }
    final notifications = settings['notifications'] ?? false;
    if (notifications is! bool) {
      throw BuildError('notifications must be true or false.');
    }
    final accounts = settings['accounts'] ?? false;
    if (accounts is! bool) {
      throw BuildError('accounts must be true or false.');
    }
    final types = settings['account_types'] ?? const <Object?, Object?>{};
    if (types is! Map ||
        types.entries.any(
          (e) =>
              !RegExp(r'^[a-z0-9_]+$').hasMatch('${e.key}') || e.value is! Map,
        )) {
      throw BuildError(
        'account_types maps a key of letters and digits to name, icon_small '
        'and icon.',
      );
    }
    File? picture(Map<Object?, Object?> of, String key) {
      final path = of[key];
      if (path == null) return null;
      final file = File(p.join(project.path, '$path'));
      if (!file.existsSync()) throw BuildError('No file at ${file.path}.');
      return file;
    }

    return ProjectConfig(
      id: id,
      title: line('title', name),
      version: version,
      buildNumber: build.length > 1 ? build.last : '',
      vendor: line('vendor', 'Unknown'),
      packageName: name,
      icon: image('icon'),
      splashIcon: image('splash_icon'),
      requiredMemory: memory,
      skipNative: {for (final name in skip) '$name'},
      softwareRenderer: renderer == 'software',
      notifications: notifications,
      accounts: accounts,
      accountIconSmall: image('account_icon_small'),
      accountIcon: image('account_icon'),
      accountCategory: settings['account_category'] == null
          ? null
          : line('account_category', ''),
      accountTypes: [
        for (final MapEntry(:key, :value) in types.entries)
          AccountType(
            key: '$key',
            name: '${(value as Map)['name'] ?? key}',
            iconSmall: picture(value, 'icon_small'),
            icon: picture(value, 'icon'),
          ),
      ],
    );
  }

  static Map<Object?, Object?>? _read(Directory project, String name) {
    final file = File(p.join(project.path, name));
    if (!file.existsSync()) return null;
    try {
      final yaml = loadYaml(file.readAsStringSync());
      return yaml is Map ? yaml : null;
    } on YamlException catch (e) {
      throw BuildError('$name is not valid YAML: ${e.message}');
    }
  }
}
