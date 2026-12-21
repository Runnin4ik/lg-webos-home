#!/bin/sh
# Optional: trim the preload policy (fewer resident apps, more free RAM).
# Writes $PERSIST/preloadmanager.json; enable with `touch $PERSIST/preload-trim.enabled`.
# The config path is the one on webOS TV Lite 4.x; on other firmware adjust SRC.
# Rollback: umount the file and remove the flag.
SRC=/etc/configd/layers/distro/hd1080-lite/com.webos.service.preloadmanager.json
DST=/var/luna/preferences/webosbrew/preloadmanager.json

mount -o remount,rw /var/luna/preferences 2>/dev/null

node -e '
var fs = require("fs");
var src = process.argv[1], dst = process.argv[2];
var j = JSON.parse(fs.readFileSync(src));
var off = [
  "com.webos.app.fullhome",
  "com.webos.app.tips",
  "amazon",
  "pooq",
  "netflix",
  "youtube.leanback.v4",
  "com.webos.app.browser"
];
j.supportAppList.forEach(function (a) { if (off.indexOf(a.id) >= 0) a.isEnabled = false; });
j.maxPreloadApp = 2;
fs.writeFileSync(dst, JSON.stringify(j, null, 4));
var on = j.supportAppList.filter(function (a) { return a.isEnabled; }).map(function (a) { return a.id; });
console.log("preload ON: " + on.join(", "));
' "$SRC" "$DST" || exit 1

mount | grep -q "on $SRC type" || mount --bind "$DST" "$SRC" || exit 1
mount | grep "$SRC"
