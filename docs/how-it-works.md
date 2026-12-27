# How it works

webOS runs native "PDK" apps: 32-bit ARM programs that draw with SDL 1.2 and OpenGL ES 2 and are
linked against a soft-float glibc. A TouchPad's is 2.8. Flutter's ARM engine is hard-float and
needs a newer one. So a package holds two kinds of program that talk to each other.

```
launcher (soft-float, the device's libraries)
  SDL window, touch, keyboard, audio, service bus, log
    │  local socket
    ├── flutter_host (hard-float, its own glibc)  draws with the GPU
    └── host_sw      (hard-float, its own glibc)  draws in software
```

## The launcher (`native/launcher`)

webOS starts this. It is linked against stand-ins for the device's libraries (`native/stubs`), so
building needs nothing from a device. It starts a Flutter program through the package's own
loader, `lib/ld`, and does whatever needs the device's libraries on its behalf.

It starts `flutter_host` first and falls back to `host_sw` when that program fails or draws nothing
for 30 seconds. A state file records a GPU start in progress: if the whole app went down, the next
start goes straight to software. `renderer: software` does so always.

## The Flutter programs (`native/host`)

Each embeds the Flutter engine. `gpu.c` forwards OpenGL ES calls to the launcher, using code from
Lunacy (`native/vendor/lunacy`), which the launcher replays on the device's GPU (`replay.c`).
`software.c` draws into a file both sides map into memory.

webOS keeps the screen the device's own way up, so an app turns its own picture: the launcher reads
the accelerometer (`tilt.c`), and the program decides the turn and maps touches back. Flutter draws
each frame off screen (`gpu.c` is its compositor), so it can be drawn turned, and part of the way
round while a turn is animating (`spin.h`, `turned_quad.h`). In software the launcher does the same
with the picture.

`gio.c` is a stand-in for GIO, which Flutter asks for the app's ID to name the app's data folder.
Without it the folder takes the program's name, which differs between the two programs.

## The build (`lib/src`)

1. `app_compiler.dart` compiles the app's Dart to ARM and bundles its assets.
2. `runtime_builder.dart` builds the launcher and programs. The result is the same for every app
   and is cached. Raise `_recipe` there when the compile commands change.
3. `native_libraries.dart` runs packages' build scripts for webOS.
4. `ipk.dart` writes the package.

`sysroot.dart` assembles headers and libraries from pinned Debian packages: jessie's glibc 2.19,
and buster's libstdc++ for C++17.

`elf.dart` reorders two relocation tables in each hard-float and soft-float binary, because the
older loaders expect them in the other order.

## Testing without a device

Lunacy runs PDK apps on an Android phone, and `tool/lunacy.sh` installs and starts them there. It
is not a TouchPad: it has another kernel, another GPU and its own stand-ins for webOS's libraries.
