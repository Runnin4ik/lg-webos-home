#!/bin/sh
# Launch an app through luna. luna-send REQUIRES a payload argument:
# without it the binary prints its help screen.
ID="$1"
case "$ID" in
  '' | *[!A-Za-z0-9._-]*) echo "bad id" >&2; exit 2 ;;
esac
exec /usr/bin/luna-send -n 1 luna://com.webos.applicationManager/launch "{\"id\":\"$ID\"}"
