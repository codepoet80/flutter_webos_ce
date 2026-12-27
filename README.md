# flutter_webos_ce

Build a Flutter app as a webOS package (`.ipk`) for the HP TouchPad, Lunacy and LuneOS.

## Install

You need Flutter 3.50.3 and an Android NDK (for its compiler). macOS is tested; Linux should
work but has not been tried.

    dart pub global activate --source path .

## Build

In your Flutter project:

    flutter_webos_ce build

The first build asks before downloading the engine and Debian's C library (checked by
SHA-256, kept in `~/.cache/flutter_webos_ce`). The package is written to `build/webos/`.
The first build also lets Dart fetch its ARM compiler, after asking.
`--yes` downloads without asking; `-o <dir>` writes elsewhere.

Settings are optional, in `flutter_webos_ce.yaml` beside `pubspec.yaml`:

    id: com.example.player      # default: com.example.<package name>
    title: Player               # default: the package name
    version: 1.0.0              # default: from pubspec.yaml
    vendor: You                 # default: Unknown
    icon: assets/icon64.png     # 64x64; default: a plain square
    splash_icon: assets/icon192.png  # 192x192, shown while starting; default: the icon
    required_memory: 192        # megabytes
    skip_native: [some_package] # build scripts not to run
    renderer: software          # if the GPU freezes the app; the default is gpu
    notifications: true         # the app can post webOS banners

## Install on a device

TouchPad, in developer mode: `palm-install build/webos/<file>.ipk`, or webOS Quick Install.
On LuneOS, turn on "Legacy webOS games" first. For Lunacy, see `tool/lunacy.sh`.

An app can tell it is running on webOS, where `Platform.isLinux` is also true:

```dart
const isWebOS = bool.fromEnvironment('FLUTTER_WEBOS');
```

Native code that a package builds with a build script (`hook/build.dart`) is compiled for webOS,
against glibc 2.19. A script that downloads ready-made libraries does so as it would in any Flutter
build, without asking here. Plugins that build native code with CMake are not compiled.
The sqlite3 package would download a ready-made library: the tool compiles SQLite's source
instead, fetched after asking, unless the app has its own `hooks: user_defines:`. flutter_soloud is built without the Opus,
Vorbis and Ogg FLAC libraries it would download. C++ is compiled against Debian buster's
libstdc++, which is linked into the library.

webOS has no system fonts the engine can find, so the package gets the Flutter SDK's Roboto,
under its own name and as Arial, unless the app bundles those. Text asking for a font the app
does not have is drawn in Arial's stand-in.

The app writes a log to `/media/internal/<app id>.log`, on the device's USB drive.

## The user's files

`Platform.environment['FLUTTER_WEBOS_MEDIA']` is the folder a computer sees over USB,
`/media/internal` on a device. Use it rather than the path: in Lunacy the files are elsewhere.

## webOS services

The `flutter_webos/bus` channel calls webOS's service bus. Send, as UTF-8,
`id\nsubscribe\nuri\npayload`, where `id` is a number of your choosing and `subscribe`
is `1` for a call that keeps answering. Each answer arrives on the same channel as
`id\njson`. A request or answer can be 4096 bytes at most. A TouchPad makes the call
through `PDL_ServiceCall`; Lunacy does not have it, so `luna-send` is used there.

## Notifications

With `notifications: true` in flutter_webos_ce.yaml the package carries a second, hidden
app, `<id>.notify`, because webOS lets only a JavaScript app post a banner. To post one,
launch it over the bus (`palm://com.palm.applicationManager/launch`) with
`{"id": "<id>.notify", "params": {"title": "...", "body": "..."}}`; `{"clear": true}`
takes it away, and a tap on it opens your app. `FLUTTER_WEBOS_APP_ID` in the
environment is your app's ID.

## In front or not

When the app's card leaves the front, the program's lifecycle goes to `paused`, and
back to `resumed` when it returns, so `AppLifecycleListener` works as on a phone.

## Typing

Text fields open the device's keyboard, and the back gesture goes back a page. The keyboard
covers the bottom of the app, which is not told how much. Copy and paste, and words composed by
an input method, do not work.

While the keyboard is wanted, the bottom of the screen is reported as covered
(`MediaQuery.viewInsets`). webOS gives a PDK app no height, so it is worked out from
the screen's density (`PDL_GetScreenMetrics`): 50 mm, at most half the screen.

## Sound

A library that looks for JACK, as miniaudio does (flutter_soloud uses it), finds a stand-in
that plays through the device's SDL at 44.1 kHz. Recording is not supported.

## Not supported yet

Pause and resume, rotation and screen scaling,
platform services, plugins with CMake native code, and `flutter run`. Plugins written in Dart are
compiled in, but none has been tried on a device.
Apps built for Linux see `Platform.isLinux`.

## Tests

    dart test            # everything; the slow tests need the NDK and cached downloads
    dart test -x slow

## Licenses

See `native/vendor/NOTICE`.
