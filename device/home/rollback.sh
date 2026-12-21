#!/bin/sh
# Roll back to the stock LG Home: remove the boot flag, unmount, purge snapshots, relaunch.
PERSIST=/var/luna/preferences/webosbrew
SRC=/usr/palm/applications/com.webos.app.fullhome
CKPT=/mnt/lg/cmn_data/checkpoint

rm -f "$PERSIST/fullhome-ui.enabled"
umount "$SRC" 2>/dev/null
rm -rf "$CKPT/com.webos.app.fullhome" /tmp/checkpoint/com.webos.app.fullhome \
       /tmp/checkpoint/hash_check_com.webos.app.fullhome

PID=$(ps -eo pid,args | grep '/usr/bin/com.webos.app.fullhome {' | grep -v 'sh -c' | awk '{print $1}' | head -1)
[ -n "$PID" ] && kill -9 "$PID" 2>/dev/null
sleep 2
luna-send -n 1 luna://com.webos.applicationManager/launch '{"id":"com.webos.app.fullhome"}' >/dev/null 2>&1
sleep 3

echo "--- mount (must be empty) ---"
mount | grep "$SRC"
echo "--- process ---"
ps -eo pid,etimes,rss,args | grep '/usr/bin/com.webos.app.fullhome {' | grep -v 'sh -c' | head -1 | cut -c1-70
