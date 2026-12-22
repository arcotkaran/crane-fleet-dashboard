#!/bin/sh
# Runs ON A CRANE'S VISION PC, sent by vision-check.bat. Read-only:
# lists the Docker containers and their CPU and memory. Keep line endings as LF.
export LC_ALL=C

to_json_array() {
  tr -d '\000-\010\013-\037\177' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' \
    | awk 'BEGIN { printf "[" } NF { printf "%s\"%s\"", (n++ ? "," : ""), $0 } END { printf "]" }'
}

if ! command -v docker >/dev/null 2>&1; then
  printf '{"connected":true,"docker_error":["docker command not found"],"ps":[],"stats":[]}\n'
  exit 0
fi

PS=$(docker ps -a --format '{{.Names}}|{{.Status}}' 2>&1)
RC=$?
if [ "$RC" -ne 0 ]; then
  printf '{"connected":true,"docker_error":%s,"ps":[],"stats":[]}\n' "$(printf '%s\n' "$PS" | head -n 3 | to_json_array)"
  exit 0
fi

STATS=$(timeout 10 docker stats --no-stream --format '{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}|{{.MemPerc}}' 2>/dev/null)
printf '{"connected":true,"docker_error":null,"ps":%s,"stats":%s}\n' \
  "$(printf '%s\n' "$PS" | to_json_array)" "$(printf '%s\n' "$STATS" | to_json_array)"
