#!/bin/sh
# Install the QML Home: copy the stock package to persistent storage, replace qml/main.qml,
# bind-mount it over the stock Home app, restart the Home process, roll back on failure.
#
# Usage (on the TV, as root): sh /tmp/install-home.sh [/tmp/fullhome.qml]
PERSIST=/var/luna/preferences/webosbrew
SRC=/usr/palm/applications/com.webos.app.fullhome
DST="$PERSIST/fullhome-ui"
QML="${1:-/tmp/fullhome.qml}"
CKPT=/mnt/lg/cmn_data/checkpoint

purge() {
  rm -rf "$CKPT/com.webos.app.fullhome" /tmp/checkpoint/com.webos.app.fullhome \
         /tmp/checkpoint/hash_check_com.webos.app.fullhome
}
home_pid() {
  ps -eo pid,args | grep '/usr/bin/com.webos.app.fullhome {' | grep -v 'sh -c' | awk '{print $1}' | head -1
}

[ -f "$QML" ] || { echo "missing $QML"; exit 1; }

mount -o remount,rw /var/luna/preferences 2>/dev/null
[ -d "$DST" ] || cp -a "$SRC" "$DST"
[ -f "$DST/qml/main.original.qml" ] || cp -f "$DST/qml/main.qml" "$DST/qml/main.original.qml"
cp -f "$QML" "$DST/qml/main.qml" || exit 1
mount | grep -q "on $SRC type" || mount --bind "$DST" "$SRC" || exit 1

purge
PID=$(home_pid)
[ -n "$PID" ] && kill -9 "$PID" 2>/dev/null
sleep 1
purge
luna-send -n 1 luna://com.webos.applicationManager/launch '{"id":"com.webos.app.fullhome"}' >/dev/null 2>&1

i=0; PID=""
while [ $i -lt 15 ]; do
  sleep 1
  PID=$(home_pid)
  [ -n "$PID" ] && break
  i=$((i + 1))
done

if [ -n "$PID" ]; then
  purge
  echo "OK pid=$PID"
else
  echo "FAILED: Home did not start, rolling back to stock"
  umount "$SRC" 2>/dev/null
  [ -f "$DST/qml/main.original.qml" ] && cp -f "$DST/qml/main.original.qml" "$DST/qml/main.qml"
  purge
  luna-send -n 1 luna://com.webos.applicationManager/launch '{"id":"com.webos.app.fullhome"}' >/dev/null 2>&1
  exit 1
fi
