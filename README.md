# flutter_webos_ce

Build a Flutter app as a webOS package (`.ipk`), for the HP TouchPad (webOS CE),
[Lunacy](https://github.com/webOSArchive/Lunacy) and LuneOS.

## Status

Experimental. Packages built by this tool have run in Lunacy on an Android phone. They have **not**
run on a TouchPad or on LuneOS yet. A hand-built forerunner of the same design did run on both,
drawing in software on the TouchPad. Reports from real devices are welcome; see
[Reporting a problem](#reporting-a-problem).

## Requirements

- macOS. Linux should work but has not been tried.
- Flutter 3.41 (Dart 3.11) or newer. The tool downloads the ARM engine that matches your version, from
  [ardera/flutter-ci](https://github.com/ardera/flutter-ci/releases), and checks it against the
  SHA-256 GitHub gives for it. A version with no published engine cannot be built. Only 3.50.3
  has been tried; if another breaks, please
  [open an issue](https://github.com/hanskokx/flutter_webos_ce/issues).
- An Android NDK, for its compiler. `ANDROID_NDK_HOME` names one; otherwise the newest under
  `ANDROID_HOME` or the usual SDK folder is used.

## Quick start

    git clone https://github.com/hanskokx/flutter_webos_ce.git
    dart pub global activate --source path flutter_webos_ce

Then, in your Flutter project (after `flutter pub get`):

    flutter_webos_ce build

The package is written to `build/webos/`. `-o <dir>` writes it elsewhere.

The first build asks before downloading the engine, Debian's C and C++ libraries and Dart's ARM
compiler. The files it downloads itself are checked by SHA-256 (for Flutter versions other than 3.50.3, the
engine's is looked up on GitHub) and kept in
`~/.cache/flutter_webos_ce` (or `FLUTTER_WEBOS_CE_CACHE`). `--yes` downloads without asking.

## Install on a device

- **TouchPad**, in developer mode: `palm-install build/webos/<file>.ipk`, or webOS Quick Install.
- **LuneOS:** turn on "Legacy webOS games" first, then install the `.ipk`.
- **Lunacy** on a phone connected over `adb`, from this repository:

      tool/lunacy.sh install <file.ipk>
      tool/lunacy.sh launch <app id>
      tool/lunacy.sh stop <app id>

## Hot reload

    flutter_webos_ce run

This builds a debug package, installs and starts it in Lunacy on a connected phone, and hands over
to `flutter attach`: `r` reloads, `R` restarts, `q` quits, and DevTools works as it usually does.
`-d <serial>` picks among several phones. The package is written to `build/webos/debug/`.

It is Lunacy only, for now: a TouchPad and LuneOS take release packages. A debug build is bigger
and much slower than a release one, and stays installed until you install a `build` over it. Its
VM service listens on the phone itself, behind a random code that is written to the app's log.
The command is `flutter_webos_ce run`; `flutter run` does not know about webOS.

Two things work differently from `flutter run`. The app's `print` output is not shown; it is in the
app's log (see [Reporting a problem](#reporting-a-problem)). And after a hot restart (`R`), the
[webOS plugins](#plugins) are no longer registered: quit and run again.

## Settings

All optional, in `flutter_webos_ce.yaml` beside `pubspec.yaml`:

```yaml
id: com.example.player           # default: com.example.<package name>
title: Player                    # default: the package name
version: 1.0.0                   # default: from pubspec.yaml
vendor: You                      # default: Unknown
icon: assets/icon64.png          # 64x64; default: a plain square
splash_icon: assets/icon192.png  # 192x192, shown while starting
required_memory: 192             # megabytes
skip_native: [some_package]      # packages whose native code is not built
renderer: software               # if the GPU freezes the app; default: gpu
notifications: true              # the app can post webOS banners
accounts: true                   # an account type, to list sign-ins in Accounts
account_icon_small: webos/account-32.png   # 32 pixels square
account_icon: webos/account-48.png         # 48 pixels square
account_category: Music          # the Accounts heading the types go under
account_types:                   # <id>.account.<key>, beside <id>.account
  plex:
    name: Plex
    icon_small: webos/plex-32.png
    icon: webos/plex-48.png
```

## Writing your app for webOS

`Platform.isLinux` is true on webOS. To tell it apart:

```dart
const kIsWebOS = bool.fromEnvironment('FLUTTER_WEBOS');
```

The files, service bus, notifications, lifecycle, keyboard and sound are described in
[docs/device-apis.md](docs/device-apis.md).

## Native code

Code a package builds with a build script (`hook/build.dart`) is compiled for webOS against
glibc 2.19. A script that downloads ready-made libraries does so as in any Flutter build, without
asking here.

- `sqlite3`: SQLite's source is downloaded (after asking) and compiled, unless the app has its own
  `hooks: user_defines:`.
- `flutter_soloud`: built without the Opus, Vorbis and Ogg FLAC libraries it would download.
- C++ is compiled against Debian buster's libstdc++, linked into the library.

FFI plugins that build their code with CMake (`ffiPlugin: true`) are built too, from the
`linux/CMakeLists.txt` that `flutter build linux` uses. That needs CMake, on the path or from the
Android SDK. Only libraries in the sysroot can be linked, so a plugin that looks for a desktop
library will not build; `skip_native` leaves it out.

## Plugins

A plugin's desktop side is written for GTK, which webOS does not have, so it needs a webOS side of
its own, in Dart. This repository has:

| Plugin | Add | |
| --- | --- | --- |
| `url_launcher` | `url_launcher_webos` | `http`, `https`, `mailto` and `tel` links |
| `package_info_plus` | `package_info_plus_webos` | name, ID, version and build number |
| `flutter_secure_storage` | `flutter_secure_storage_webos` | webOS's key manager; a value up to about 2 KB |

```yaml
dependencies:
  url_launcher_webos:
    git:
      url: https://github.com/hanskokx/flutter_webos_ce.git
      path: packages/url_launcher_webos
```

To write one, name a class with a static `registerWith()` in the package's pubspec, as for any
other platform. Flutter's own tool passes over the `webos` entry.

```yaml
flutter:
  plugin:
    implements: url_launcher
    platforms:
      webos:
        dartPluginClass: UrlLauncherWebOS
```

To call a webOS service, use `WebOSBus` from `packages/webos_bus`. An app that depends on it beside
a plugin package from here has to give both git entries the same `ref:`, a commit, or `pub get` cannot
resolve them. Code in C or C++ can be called
through FFI.

## Not supported

Hot reload outside Lunacy, plugins with a desktop side and no webOS one, audio recording,
sharing the clipboard with other apps, and input methods that compose words. Plugins
written in Dart are compiled in, but each needs trying on a device.

Of the fonts installed on the device only Arial is used, as the stand-in for fonts the app does not
have. Lunacy uses Roboto instead.

## Reporting a problem

Open an [issue](https://github.com/hanskokx/flutter_webos_ce/issues). A failed build prints what
to include.

The app writes a log to `/media/internal/<app id>.log`, on the device's USB drive; the previous
start's is `<app id>.log.old`. Send both, with the device, its webOS version and what you saw.

## Working on the tool

See [docs/how-it-works.md](docs/how-it-works.md).

    dart pub get
    dart analyze
    dart test            # everything; the slow tests need the NDK and cached downloads
    dart test -x slow

## Licenses

flutter_webos_ce is licensed under the [Apache License 2.0](LICENSE).

Third-party code in `native/vendor` is listed, with its licenses, in
[native/vendor/NOTICE](native/vendor/NOTICE). Every package built carries `NOTICES.txt` for what it
ships, including glibc under the LGPL.
