# What an app can use on webOS

## The user's files

`Platform.environment['FLUTTER_WEBOS_MEDIA']` is the folder a computer sees over USB,
`/media/internal` on a device. Use it rather than the path: in Lunacy the files are elsewhere.

Lunacy also lists Android's own folders in `LUNACY_PDK_MEDIA`, as `name=path` pairs joined by `:`.
A device does not set it.

## Environment

| Variable | Holds |
| --- | --- |
| `FLUTTER_WEBOS_MEDIA` | the user's files |
| `FLUTTER_WEBOS_APP_ID` | your app's ID |
| `FLUTTER_WEBOS_DPI` | the screen's dots an inch, `0` if not known |
| `FLUTTER_WEBOS_SCREEN_W`, `FLUTTER_WEBOS_SCREEN_H` | the screen's size in pixels |

## webOS services

The `flutter_webos/bus` channel calls webOS's service bus. Send, as UTF-8,
`id\nsubscribe\nuri\npayload`, where `id` is a number of your choosing and `subscribe` is `1` for a
call that keeps answering. Each answer arrives on the same channel as `id\njson`. A request or
answer can be 4096 bytes at most. A TouchPad makes the call through `PDL_ServiceCall`; Lunacy
does not have it, so `luna-send` is used there.

## Notifications

With `notifications: true` in `flutter_webos_ce.yaml` the package carries a second, hidden app,
`<id>.notify`, because webOS lets only a JavaScript app post a banner. To post one, launch it over
the bus (`palm://com.palm.applicationManager/launch`):

```json
{"id": "<id>.notify", "params": {"title": "...", "body": "..."}}
```

`{"clear": true}` as the params takes the banner away. A tap on it opens your app.

## In front or not

When the app's card leaves the front, the lifecycle goes to `paused`, and back to `resumed` when it
returns, so `AppLifecycleListener` works as on a phone. Lunacy reports leaving only after the card
has been focused once.

## Typing

Text fields open the device's keyboard, and the back gesture goes back a page. While the keyboard
is wanted, the bottom of the screen is reported as covered (`MediaQuery.viewInsets`). webOS gives a
PDK app no keyboard height, so it is estimated from the screen's density: 50 mm, at most half the
screen. It may be too much or too little on a given device.

## The screen

The interface is sized by the screen's density, and never narrower than 360 logical pixels. An app
turns with the device, using the accelerometer, over a third of a second.
`SystemChrome.setPreferredOrientations` limits which ways it turns.

webOS's rotation lock (the `rotationLock` preference) holds the app as it is. Lunacy does not tell
apps about Android's rotation lock, so there the app turns regardless.

While the keyboard shows, the app stands the screen's own way up, as the keyboard does. webOS is
not told which way the app is drawing, so its banners may stay put.

## Copy and paste

`Clipboard` works within your app. Text is not shared with other apps.

## Sound

A library that looks for JACK, as miniaudio does (and so `flutter_soloud`), finds a stand-in that
plays through the device's SDL at 44.1 kHz. Recording is not supported.

## Fonts

webOS has no system fonts the engine can find, so the package gets the Flutter SDK's Roboto, under
its own name and as Arial, unless the app bundles those. Text asking for a font the app does not
have is drawn in Arial's stand-in.

Text that names no font at all, as the labels of Flutter's desktop menus do, needs the engine to
have some system font, so the build changes it to look in the app's `sysfonts/` folder, where the
package puts Roboto. Such text is then drawn like text whose font is missing: in Arial's stand-in.

The stand-in lists the device's own `/usr/share/fonts/arial.ttf` and `arialbd.ttf` first, as links
in the package. A TouchPad has those files, so it draws in real Arial; where a link leads nowhere,
Roboto is used. Lunacy drops links when it installs a package, so there it is always Roboto. No
other font installed on the device is used.
