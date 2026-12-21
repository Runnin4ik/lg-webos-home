#!/bin/sh
# Keep the LG developer-mode session alive (official LG renewal endpoint).
# Started from boot.sh; single instance guarded by a pidfile.
LOG=/tmp/devmode-renew.log
PIDF=/tmp/devmode-renew.pid

if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null; then
  exit 0
fi
echo $$ > "$PIDF"

OK_SLEEP=${OK_SLEEP:-21600}   # 6 h when renewal works
ERR_SLEEP=${ERR_SLEEP:-1800}  # 30 min when it fails (offline, DNS, etc.)

while true; do
  TOKEN=$(cat /var/luna/preferences/devmode_enabled 2>/dev/null)
  if [ -n "$TOKEN" ]; then
    R=$(curl -s --max-time 10 "https://developer.lge.com/secure/ResetDevModeSession.dev?sessionToken=$TOKEN")
    echo "$(date -u '+%F %T') renew: ${R:-<no response>}" >> "$LOG"
    case "$R" in
      *'"success"'*) SLEEP=$OK_SLEEP ;;
      *) SLEEP=$ERR_SLEEP ;;
    esac
  else
    echo "$(date -u '+%F %T') renew: no token" >> "$LOG"
    SLEEP=$ERR_SLEEP
  fi
  if [ "$(wc -c < "$LOG" 2>/dev/null)" -gt 20000 ]; then
    tail -c 5000 "$LOG" > "$LOG.tmp" && mv -f "$LOG.tmp" "$LOG"
  fi
  sleep "$SLEEP"
done
