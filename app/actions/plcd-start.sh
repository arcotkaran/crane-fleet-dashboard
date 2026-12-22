#!/bin/sh
# Runs ON THE CRANE, sent by crane-action.bat. Keep line endings as LF.
SERVICE=plcd
ACTION=start

IFS= read -r P
# The password arrives from Windows with a trailing carriage return; sudo must not see it.
P=$(printf '%s' "$P" | tr -d '\r')
export LC_ALL=C
T=$(mktemp)
# Output goes to a file: a daemon that inherits a pipe would make this hang forever.
printf '%s\n' "$P" | sudo -S -p '' service "$SERVICE" "$ACTION" >"$T" 2>&1
RC=$?
OUT=$(head -n 40 "$T" | tr -d '\000-\010\013-\037\177' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{printf "%s\\n", $0}')
rm -f "$T"
if [ "$RC" -eq 0 ]; then OK=true; else OK=false; fi
printf '{"ok":%s,"exit_code":%d,"output":"%s"}\n' "$OK" "$RC" "$OUT"
