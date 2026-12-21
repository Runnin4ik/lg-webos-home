#!/bin/sh
# LG telemetry/ad debloat for webOS 4.x (no systemd, busybox init).
# Adapted from lasharor/cleanyourtv-WebOS scripts/debloat-stop.sh:
#   - there is no systemctl here, so the daemons are killed directly;
#   - every existing binary gets a do-nothing stub bind-mounted over it, so
#     ls-hubd cannot start it again until the next boot without this hook;
#   - admanager is deliberately NOT touched: HBO Max / Disney+ wait for it at start.
# RAM-only: nothing on the read-only image is changed. Undo: debloat-undo.sh or a
# reboot without boot.sh.
PERSIST=/var/luna/preferences/webosbrew
STUB="$PERSIST/stub-noop"
LOG=/tmp/debloat.log

say() { echo "$(date '+%F %T') $*" >> "$LOG"; }

if [ ! -x "$STUB" ]; then
  printf '#!/bin/sh\nexit 0\n' > "$STUB"
  chmod 755 "$STUB"
fi

BINS="remotelogger service-logger contentminer nudge sportsalarm acr2 adoverlay-service"
for b in $BINS; do
  p="/usr/sbin/$b"
  [ -e "$p" ] || continue
  if ! grep -q " $p " /proc/mounts; then
    mount --bind "$STUB" "$p" 2>/dev/null && say "stubbed $p" || say "stub FAILED $p"
  fi
  pkill -9 -f "^/usr/sbin/$b" 2>/dev/null && say "killed $b"
done
say "done"
