#!/bin/sh
# Runs ON A CRANE'S VISION PC as visionops, sent by vision-action.bat.
# Restarts the stack: docker-compose down, then docker-compose up -d.
# Stops at the first failure. Keep line endings as LF.
export LC_ALL=C
O=$(mktemp)
# Output goes to a file: a process that inherits a pipe would make this hang forever.
(
  cd "$HOME/vision" || exit 2
  echo "--> docker-compose down"
  docker-compose down || exit 3
  echo "--> docker-compose up -d"
  docker-compose up -d
) >"$O" 2>&1
RC=$?
OUT=$(tail -n 40 "$O" | tr -d '\000-\010\013-\037\177' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{printf "%s\\n", $0}')
rm -f "$O"
if [ "$RC" -eq 0 ]; then OK=true; else OK=false; fi
printf '{"ok":%s,"exit_code":%d,"output":"%s"}\n' "$OK" "$RC" "$OUT"
