
CRANE_TELEMETRY_SCRIPT_END
# Output goes to a file: a daemon that inherits a pipe would make this hang forever.
printf '%s\n' "$P" | sudo -S -p '' bash "$S" >"$O" 2>&1
RC=$?
OUT=$(tail -n 40 "$O" | tr -d '\000-\010\013-\037\177' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{printf "%s\\n", $0}')
rm -f "$S" "$O"
if [ "$RC" -eq 0 ]; then OK=true; else OK=false; fi
printf '{"ok":%s,"exit_code":%d,"output":"%s"}\n' "$OK" "$RC" "$OUT"
