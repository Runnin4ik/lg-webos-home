#!/bin/sh
# Undo device/debloat.sh without a reboot: lift the stubs. The services come back
# on the next launch (ls-hubd starts them on demand) or at the next boot without boot.sh.
for b in remotelogger service-logger contentminer nudge sportsalarm acr2 adoverlay-service; do
  p="/usr/sbin/$b"
  grep -q " $p " /proc/mounts && umount "$p" 2>/dev/null && echo "unmounted $p"
done
echo "stubs lifted; reboot to get the daemons back for sure"
