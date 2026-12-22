#!/bin/sh
# Persistent boot hook for a rooted LG webOS 4.x TV.
# Invoked from the Homebrew Channel startup script (or an init.d hook):
#   [ -f /var/luna/preferences/webosbrew/boot.sh ] && sh /var/luna/preferences/webosbrew/boot.sh 200>&-
# Idempotent; runs once per boot. Everything it changes lives in RAM (bind mounts, processes);
# the files it reads live in /var/luna/preferences/webosbrew (p53, survives reboots).
PERSIST=/var/luna/preferences/webosbrew

# run once per boot (/tmp is a tmpfs)
[ -e /tmp/webosbrew.boot.done ] && exit 0
touch /tmp/webosbrew.boot.done

# 0. LG dev-mode token must stay a regular file: if it is a directory (left by root
#    exploits) or missing, LG's start-devmode.sh will not bring up sshd on the next boot.
DM=/var/luna/preferences/devmode_enabled
if [ -s "$PERSIST/devmode_token" ] && [ ! -f "$DM" ]; then
  mount -o remount,rw /var/luna/preferences 2>/dev/null
  rm -rf "$DM"
  cp -f "$PERSIST/devmode_token" "$DM"
  chown 5258:5000 "$DM" 2>/dev/null
  chmod 644 "$DM"
fi

# 1. restore the root SSH key (in case /home was reset)
if [ -f "$PERSIST/authorized_keys" ]; then
  mkdir -p /home/root/.ssh
  cp -f "$PERSIST/authorized_keys" /home/root/.ssh/authorized_keys
  chmod 700 /home/root/.ssh
  chmod 600 /home/root/.ssh/authorized_keys
  chown -R 0:0 /home/root/.ssh
fi

# 2. swap tuning
echo 30 > /proc/sys/vm/swappiness 2>/dev/null

# 3. /etc/hosts: pristine base + LG update block + ad/telemetry block
BASE="$PERSIST/hosts.base"
H=/tmp/hosts.opt
if [ -f "$BASE" ]; then cp -f "$BASE" "$H"; else cp /etc/hosts "$H" 2>/dev/null || : > "$H"; fi
printf "\n# webosbrew: block LG update servers\n" >> "$H"
printf "127.0.0.1 snu.lge.com su-dev.lge.com su.lge.com su-ssl.lge.com\n" >> "$H"
printf "::1 snu.lge.com su-dev.lge.com su.lge.com su-ssl.lge.com\n" >> "$H"
printf "\n# webosbrew: ad/telemetry block\n" >> "$H"
printf "127.0.0.1 fts.lge.com lgsmartad.com www.lgsmartad.com cjpowercast.com lgad.cjpowercast.com ad.lgappstv.com\n" >> "$H"
printf "::1 fts.lge.com lgsmartad.com www.lgsmartad.com cjpowercast.com lgad.cjpowercast.com ad.lgappstv.com\n" >> "$H"
printf "\n# ad servers (add your LG country code: <cc>.ad/info.lgsmartad.com)\n" >> "$H"
printf "127.0.0.1 eic.ads.lgtvcommon.com nl.ad.lgsmartad.com nl.info.lgsmartad.com ru.ad.lgsmartad.com ru.info.lgsmartad.com\n" >> "$H"
printf "::1 eic.ads.lgtvcommon.com nl.ad.lgsmartad.com nl.info.lgsmartad.com ru.ad.lgsmartad.com ru.info.lgsmartad.com\n" >> "$H"
chmod 644 "$H"
umount /etc/hosts 2>/dev/null
mount --bind "$H" /etc/hosts 2>/dev/null || true

# 4. root shells: 2222 is ours; 22/23 may be started by HBC and die with it
[ -x "$PERSIST/dropbear" ] && {
  ps -eo args | grep -q "[d]ropbear -R -p 2222" || ( "$PERSIST/dropbear" -R -p 2222 </dev/null >/dev/null 2>&1 & )
}
if [ -x "$PERSIST/telnetd" ]; then
  ps | grep -q "[t]elnetd" || ( "$PERSIST/telnetd" -l /bin/sh </dev/null >/dev/null 2>&1 & )
fi

# 5. keep the LG dev-mode session alive (official renewal endpoint)
if [ -x "$PERSIST/renew.sh" ]; then
  ( "$PERSIST/renew.sh" </dev/null >/dev/null 2>&1 & )
fi

# 6. our QML Home: bind-mount the patched package over the stock one
FH_APP=/usr/palm/applications/com.webos.app.fullhome
if [ -f "$PERSIST/fullhome-ui.enabled" ] && [ -d "$PERSIST/fullhome-ui/qml" ]; then
  mount | grep -q "on $FH_APP type" || mount --bind "$PERSIST/fullhome-ui" "$FH_APP" 2>/dev/null
fi

# 6a. LG telemetry/ad debloat: kill + stub the daemons (RAM-only), ~30 s after boot,
#     only while our Home is mounted (the stock Home wants some of those services).
if [ -f "$PERSIST/fullhome-ui.enabled" ] && [ -f "$PERSIST/debloat.sh" ]; then
  ( sleep 30; sh "$PERSIST/debloat.sh" ) </dev/null >/dev/null 2>&1 &
fi

# 6b. drop stale Home snapshots so the patched QML is what gets restored
rm -rf /mnt/lg/cmn_data/checkpoint/com.webos.app.fullhome \
       /tmp/checkpoint/com.webos.app.fullhome \
       /tmp/checkpoint/hash_check_com.webos.app.fullhome

# 7. trimmed preload policy (optional, flag preload-trim.enabled)
PRELOAD_CFG=/etc/configd/layers/distro/hd1080-lite/com.webos.service.preloadmanager.json
if [ -f "$PERSIST/preload-trim.enabled" ] && [ -f "$PERSIST/preloadmanager.json" ]; then
  mount | grep -q "on $PRELOAD_CFG type" || mount --bind "$PERSIST/preloadmanager.json" "$PRELOAD_CFG" 2>/dev/null
fi

# 8. keep RAM: stop the preload daemon and drop its resident apps, but only shortly after boot
if [ "$(cut -d. -f1 /proc/uptime)" -lt 600 ]; then
  initctl stop webos-preload-manager >/dev/null 2>&1
  for p in $(ps -eo pid,args | grep -E '[c]om.webos.app.fullhome|[y]outube.leanback.v4|[c]om.webos.app.browser' | awk '{print $1}'); do
    kill "$p" 2>/dev/null
  done
  for p in $(ps -eo pid,args | grep '[o]rg.webosbrew.hbchannel.service' | awk '{print $1}'); do
    kill "$p" 2>/dev/null
  done
fi

# 9. local bridge (Home QML -> luna-send). home-bridge.js is 644 on purpose: run it with node.
if [ -f "$PERSIST/home-bridge.js" ] && command -v node >/dev/null 2>&1; then
  ps -eo args | grep -q "[h]ome-bridge.js" || ( node "$PERSIST/home-bridge.js" </dev/null >/dev/null 2>&1 & )
fi

echo "webosbrew: swappiness=$(cat /proc/sys/vm/swappiness) hosts_lines=$(wc -l < /etc/hosts)" > /tmp/webosbrew.applied

# 9b. bring our Home to the front after boot (covers the "channels not configured" Live TV screen)
if [ -f "$PERSIST/home-boot.sh" ]; then
  ( sh "$PERSIST/home-boot.sh" </dev/null >/dev/null 2>&1 & )
fi
