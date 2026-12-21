#!/bin/sh
# Bring our QML Home (com.webos.app.fullhome) to the front after a cold boot.
# The TV starts Live TV by default (bootd asks utp.externaldevice/getLastInput),
# which on a TV without channels shows a "channels are not configured" screen.
#
# Note: launching com.webos.app.fullhome does NOT change getForegroundAppInfo
# (it keeps reporting com.webos.app.livetv), but surface-manager does show it:
# /tmp/var/log/messages gets `LSM NL_VSC {"app_id":"com.webos.app.fullhome","visible":true}`.
# So we check the surface-manager log (falling back to the process list) instead
# of asking the app manager who is in front. At most MAX_TRIES launches; nothing
# is done once a real app is in front.

PERSIST=/var/luna/preferences/webosbrew
HOME_ID=com.webos.app.fullhome
LOG=/tmp/home-boot.log
MAX_TRIES=3

say() { echo "$(date '+%F %T') $*" >> "$LOG"; }

luna_ready() {
  luna-send -n 1 luna://com.webos.applicationManager/getForegroundAppInfo '{}' > /dev/null 2>&1
}

fg() {
  luna-send -n 1 luna://com.webos.applicationManager/getForegroundAppInfo '{}' 2>/dev/null |
    sed -n 's/.*"appId":"\([^"]*\)".*/\1/p'
}

home_visible() {
  if grep -q 'LSM NL_VSC.*com.webos.app.fullhome' /tmp/var/log/messages 2>/dev/null; then
    grep 'LSM NL_VSC' /tmp/var/log/messages | grep 'com.webos.app.fullhome' |
      tail -1 | grep -q '"visible":true'
  else
    ps -eo args | grep -q '/usr/bin/com.webos.app.fullhome {'
  fi
}

# screens the TV itself shows right after a cold boot; anything else means the
# user (or an app) is already in charge and we stay out of the way
boot_screen() {
  case "$1" in
    ''|com.webos.app.home|com.webos.app.fullhome|com.webos.app.livetv|\
    com.webos.app.hdmi1|com.webos.app.hdmi2|com.webos.app.hdmi3|com.webos.app.hdmi4)
      return 0 ;;
  esac
  return 1
}

# 1. wait for the luna bus (up to 60 s)
i=0
while [ $i -lt 60 ]; do
  luna_ready && break
  sleep 1; i=$((i + 1))
done
say "luna ready after ${i}s"

# 2. the Home app must exist before anything is launched
luna-send -n 1 luna://com.webos.applicationManager/getAppInfo "{\"id\":\"$HOME_ID\"}" 2>/dev/null |
  grep -q '"appInfo"' || { say "home app missing, exit"; exit 0; }

sleep 2

# 3. launch Home once; the app manager may take a few seconds to start it
n=0
while [ $n -lt $MAX_TRIES ]; do
  cur=$(fg)
  if ! boot_screen "$cur"; then
    say "foreground=$cur is not a boot screen, leaving it alone"
    exit 0
  fi
  if home_visible; then
    say "home already visible (foreground=$cur)"
    exit 0
  fi
  say "foreground=$cur -> launching home (try $((n + 1)))"
  luna-send -n 1 luna://com.webos.applicationManager/launch "{\"id\":\"$HOME_ID\"}" > /dev/null 2>&1
  sleep 6
  n=$((n + 1))
done

if home_visible; then say "home visible, foreground=$(fg)"; else say "finished, home NOT visible, foreground=$(fg)"; fi
