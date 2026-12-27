#!/bin/sh
# For testing in Lunacy on a connected phone:
#   tool/lunacy.sh install <file.ipk> | launch <app id> | stop <app id>
ADB=${ADB:-adb}
command -v "$ADB" >/dev/null || ADB=$HOME/Library/Android/sdk/platform-tools/adb
NOVACOM="$(cd "$(dirname "$0")" && pwd)/novacom.py"
novacom() { python3 -I "$NOVACOM" "$@"; }
"$ADB" forward tcp:6969 localabstract:org.webosarchive.lunacy.novacomd >/dev/null || exit 1
stop() {
  novacom run /bin/sh -c 'for p in /proc/[0-9]*; do a=$(tr "\0" " " < $p/cmdline 2>/dev/null); [ ${p#/proc/} != $$ ] && case "$a" in *libqemu-arm.so*'"$1"'*) kill ${p#/proc/};; esac; done' >/dev/null
}
case $1 in
install)
  novacom put "$2" /media/internal/.developer/flutter-app.ipk >/dev/null || exit 1
  novacom run /usr/bin/luna-send -n 12 palm://com.palm.appinstaller/installNoVerify \
    '{"target":"/media/internal/.developer/flutter-app.ipk","subscribe":true}' >/dev/null &
  sleep 20
  kill $! 2>/dev/null
  ;;
launch)
  stop "$2"
  "$ADB" shell input keyevent KEYCODE_WAKEUP
  novacom run /usr/bin/luna-send -n 1 palm://com.palm.applicationManager/launch "{\"id\":\"$2\"}" >/dev/null
  ;;
stop) stop "$2" ;;
*) echo "usage: $0 install <file.ipk> | launch <app id> | stop <app id>"; exit 64 ;;
esac
