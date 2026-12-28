#!/bin/sh
# Video screen saver for rooted LG webOS TVs (written on a G1, webOS 6.5.3).
#
# Bind-mounts a folder holding a QML video slideshow over LG's screen saver
# app, and keeps links usb0..usb3 in that folder pointing at a video folder
# on each USB drive. Matches brightness to the room if a light sensor is
# found (see lux.py); otherwise the screen saver just plays at normal
# brightness.
#
#   photo-screensaver.sh install   stage and mount now (until the next reboot)
#   photo-screensaver.sh enable    install, and mount at every boot
#   photo-screensaver.sh disable   unmount and stop mounting at boot
#   photo-screensaver.sh status
#   photo-screensaver.sh           (no argument) what the boot hook runs
#
# On a USB drive, videos go in a folder named LGTV_4K or Screensaver at the
# top of the drive. Log: /tmp/photo-screensaver.log
HERE=$(dirname "$(readlink -f "$0")")
BASE=/var/lib/photoscreensaver
STAGE=$BASE/stage
APP=/usr/palm/applications/com.webos.app.screensaver
HOOK=/var/lib/webosbrew/init.d/70-photo-screensaver
LOG=/tmp/photo-screensaver.log
USB_FOLDERS="LGTV_4K Screensaver screensaver"
SAVER="^/usr/bin/qml-runner .*com.webos.app.screensaver"
LIGHT_SAVED=$BASE/energySaving.saved
OLED_SAVED=$BASE/backlight.saved
NOAUTO=$BASE/auto-brightness.off
SETTINGS=luna://com.webos.service.settings
VIDEO_PATTERN='\.\(mp4\|mov\|m4v\)$'

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }
# Silently does nothing when its stdin is a closed pipe.
luna() { luna-send "$@" </dev/null; }
mounted() { grep -q " $APP " /proc/mounts; }
ours() { [ -f "$APP/.photo-screensaver" ]; }

# LG's manifest, unchanged: on webOS 6 it is already a QML app whose main is
# qml/main.qml, which the mount replaces with ours. LG's files must be visible,
# so this only runs while nothing is mounted over the app. $STAGE is writable
# runtime state, separate from this app's own read-only install under
# /media/developer/apps, so it is rebuilt from $HERE every time.
stage() {
  [ -f "$HERE/qml/main.qml" ] || { echo "missing $HERE/qml/main.qml (app not installed correctly)"; return 1; }
  grep -q '"type": *"qml"' "$APP/appinfo.json" || { echo "LG's screen saver is not QML here; not supported"; return 1; }
  mkdir -p "$STAGE" || return 1
  cp "$APP/appinfo.json" "$STAGE/appinfo.json" || return 1
  rm -rf "$STAGE/qml" "$STAGE/photos"
  cp -r "$HERE/qml" "$STAGE/qml" || return 1
  cp -r "$HERE/photos" "$STAGE/photos" || return 1
  touch "$STAGE/.photo-screensaver"
}

mount_saver() {
  mounted && { ours && return 0; log "something else is mounted over the screen saver; leaving it"; return 1; }
  [ -f "$STAGE/appinfo.json" ] && [ -f "$STAGE/qml/main.qml" ] || { log "not staged"; return 1; }
  mount --bind "$STAGE" "$APP" && log "mounted"
}

unmount_saver() {
  ours || return 0
  umount "$APP" 2>/dev/null || umount -l "$APP"
  log "unmounted"
}

# A running screen saver app keeps the old files, so it is closed - but only
# while the TV is plainly Active. Closed while it is on screen, tvpowerd is
# never told it went away: it stays in "Screen Saver Ready", ignores every new
# screen saver and answers "power is busy" until a key press or a reboot.
# The app exits when dismissed, so leaving it be just means the new files
# load the next time it starts.
restart_app() {
  pgrep -f "qml-runner.*com.webos.app.screensaver" >/dev/null 2>&1 || return 0
  state=$(luna -n 1 -w 15000 luna://com.webos.service.tvpower/power/getPowerState '{}' 2>/dev/null)
  if echo "$state" | grep -q '"state": *"Active"' && ! echo "$state" | grep -q '"processing"'; then
    luna -n 1 -w 15000 luna://com.webos.applicationManager/closeByAppId \
      '{"id":"com.webos.app.screensaver"}' >/dev/null 2>&1
  else
    echo "screen saver is showing or the TV is busy: the new version loads the next time it starts"
  fi
}

# Points usb0..usb3 at the video folders on the USB drives mounted now.
link_usb() {
  found=""
  for mp in $(awk '$2 ~ /^\/tmp\/usb\// {print $2}' /proc/mounts); do
    for name in $USB_FOLDERS; do
      [ -d "$mp/$name" ] && { found="$found $mp/$name"; break; }
    done
  done
  i=0
  for dir in $found; do
    [ $i -gt 3 ] && break
    [ "$(readlink "$STAGE/usb$i")" = "$dir" ] || { ln -sfn "$dir" "$STAGE/usb$i"; log "usb$i -> $dir"; }
    i=$((i + 1))
  done
  while [ $i -le 3 ]; do
    [ -L "$STAGE/usb$i" ] && { rm -f "$STAGE/usb$i"; log "usb$i removed"; }
    i=$((i + 1))
  done
}

# One watcher at a time: a newer start ends the older one.
watch_usb() {
  echo $$ > /tmp/photo-screensaver.watch
  while [ "$(cat /tmp/photo-screensaver.watch 2>/dev/null)" = "$$" ] && [ -f "$STAGE/appinfo.json" ]; do
    link_usb
    sleep 15
  done
}

get_energy() {
  luna -n 1 -w 5000 -a com.webos.app.screensaver $SETTINGS/getSystemSettings \
    '{"category":"picture","keys":["energySaving"]}' 2>/dev/null |
    sed -n 's/.*"energySaving":"\([a-z]*\)".*/\1/p'
}
set_energy() {
  luna -n 1 -w 5000 -a com.webos.app.screensaver $SETTINGS/setSystemSettings \
    "{\"category\":\"picture\",\"settings\":{\"energySaving\":\"$1\"}}" >/dev/null 2>&1
  [ "$(get_energy)" = "$1" ]
}

# The TV only reads its light sensor while Energy Saving is "auto". The user's
# own value is kept on disk until it is back, so a crash or a power cut in the
# middle of a screen saver cannot lose it.
light_on() {
  [ -s "$LIGHT_SAVED" ] && return 0
  cur=$(get_energy)
  case "$cur" in
    auto) return 0 ;;
    off|min|med|max) echo "$cur" > "$LIGHT_SAVED" && sync ;;
    *) return 1 ;;
  esac
  set_energy auto && log "light sensor on (energySaving was $cur)"
}
light_off() {
  [ -s "$LIGHT_SAVED" ] || return 0
  old=$(cat "$LIGHT_SAVED")
  set_energy "$old" && rm -f "$LIGHT_SAVED" && log "energySaving back to $old"
}
# lux.py keeps the exact request that undoes its change of the OLED level.
oled_off() {
  [ -s "$OLED_SAVED" ] || return 0
  luna -n 1 -w 5000 -a com.webos.app.screensaver $SETTINGS/setSystemSettings "$(cat "$OLED_SAVED")" 2>/dev/null |
    grep -q '"returnValue":true' && rm -f "$OLED_SAVED" && log "OLED level back"
}
# Energy Saving is left alone on a TV whose sensor lux.py cannot read.
watch_light() {
  echo $$ > /tmp/photo-screensaver.light
  lit=""
  readable=""
  python "$HERE/lux.py" --check && readable=1
  while [ "$(cat /tmp/photo-screensaver.light 2>/dev/null)" = "$$" ]; do
    if [ ! -f "$NOAUTO" ] && pgrep -f "$SAVER" >/dev/null; then
      [ -z "$readable" ] || [ -n "$lit" ] || { light_on && { python "$HERE/lux.py" "$OLED_SAVED" & lit=$!; }; }
    else
      [ -n "$lit" ] && { kill "$lit" 2>/dev/null; sleep 1; rm -f /tmp/photo-screensaver.dim; lit=""; }
      oled_off
      light_off
    fi
    sleep 2
  done
  [ -n "$lit" ] && kill "$lit" 2>/dev/null
}

start_watcher() {
  ( watch_usb ) </dev/null >/dev/null 2>&1 &
  ( watch_light ) </dev/null >/dev/null 2>&1 &
}

case "$1" in
  install)
    unmount_saver
    stage || exit 1
    mount_saver || exit 1
    link_usb
    start_watcher
    restart_app
    echo "installed and mounted (until reboot)"
    ;;
  enable)
    sh "$HERE/photo-screensaver.sh" install || exit 1
    ln -sf "$HERE/photo-screensaver.sh" "$HOOK"
    echo "enabled at boot: $HOOK"
    ;;
  disable)
    rm -f "$HOOK" /tmp/photo-screensaver.watch /tmp/photo-screensaver.light
    sleep 3
    oled_off
    light_off
    unmount_saver
    restart_app
    echo "disabled; LG's screen saver is back"
    ;;
  status)
    if ! mounted; then echo "screen saver: LG's (nothing mounted)"
    elif ours; then echo "screen saver: video slideshow (mounted)"
    else echo "screen saver: something else is mounted over it"; fi
    [ -L "$HOOK" ] && [ -e "$HOOK" ] && echo "boot hook: enabled" || echo "boot hook: not enabled"
    echo "built-in videos: $(ls "$STAGE/photos" 2>/dev/null | grep -i -c "$VIDEO_PATTERN")"
    python "$HERE/lux.py" --check 2>/dev/null && echo "light sensor: supported" || echo "light sensor: not supported on this firmware (fixed brightness)"
    [ -f "$NOAUTO" ] && echo "auto brightness: off" || echo "auto brightness: on"
    for i in 0 1 2 3; do
      [ -L "$STAGE/usb$i" ] && echo "usb$i: $(readlink "$STAGE/usb$i") ($(ls "$STAGE/usb$i/" 2>/dev/null | grep -v '^\._' | grep -i -c "$VIDEO_PATTERN") videos)"
    done
    ;;
  auto-on)
    rm -f "$NOAUTO"
    ;;
  auto-off)
    mkdir -p "$BASE" && touch "$NOAUTO"
    ;;
  videos)
    mkdir -p "$STAGE" && link_usb
    python "$HERE/videos.py" list "$STAGE"
    ;;
  select)
    mkdir -p "$STAGE" && python "$HERE/videos.py" save "$STAGE" "$2"
    ;;
  "")
    # Boot hook: quick, and everything long-running in the background. Quietly
    # does nothing if this app's own files are not where they should be, e.g.
    # mid-uninstall.
    [ -f "$HERE/qml/main.qml" ] || exit 0
    # Copied again each boot, so an updated app takes effect.
    mounted || stage >/dev/null || exit 0
    mount_saver
    start_watcher
    ;;
  *)
    echo "usage: $0 [install|enable|disable|status]"; exit 1
    ;;
esac
exit 0
