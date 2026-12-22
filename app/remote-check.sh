#!/bin/sh
# Runs ON THE CRANE (sent by crane-check.bat through plink). Read-only.
# Prints one line of JSON. The sudo password arrives on stdin, never on a command line.
# Keep this file's line endings as LF.
SERVICES="plcd daqd"
# The services that make up the telemetry stack: the same ones telemetry_restart.sh stops and starts.
TELEMETRY_SERVICES="gateway tsdb tsapi"

IFS= read -r P
# The password arrives from Windows with a trailing carriage return; sudo must not see it.
P=$(printf '%s' "$P" | tr -d '\r')
export LC_ALL=C

json_escape() {
  head -n 40 | tr -d '\000-\010\013-\037\177' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{printf "%s\\n", $0}'
}

A=$(head -n1 /proc/stat)
sleep 1
B=$(head -n1 /proc/stat)
CPU=$(printf '%s\n%s\n' "$A" "$B" | awk '
  NR==1 { for (i=2;i<=9;i++) t1+=$i; i1=$5+$6 }
  NR==2 { for (i=2;i<=9;i++) t2+=$i; i2=$5+$6 }
  END   { d=t2-t1; if (d<=0) print "0.0"; else printf "%.1f", 100*(d-(i2-i1))/d }')

MEM=$(awk '
  /^MemTotal:/     { t=$2 }
  /^MemAvailable:/ { a=$2; h=1 }
  /^MemFree:/      { f=$2 }
  /^Buffers:/      { b=$2 }
  /^Cached:/       { c=$2 }
  END { if (!h) a=f+b+c; u=t-a;
        printf "\"memory\":{\"total_mb\":%d,\"used_mb\":%d,\"percent\":%.1f}", t/1024, u/1024, 100*u/t }' /proc/meminfo)

# Use df's own percentage so this matches what df shows on the crane.
DISK=$(timeout 5 df -Pk /opt 2>/dev/null | awk 'NR==2 { gsub("%","",$5); printf "{\"total_mb\":%d,\"used_mb\":%d,\"percent\":%s}", $2/1024, $3/1024, $5 }')
[ -n "$DISK" ] || DISK=null

# Empty if not found; the page then shows "Not found". Only version characters are kept.
clean_version() { tr -cd 'A-Za-z0-9.:+~_-'; }
DAQD_VER=$(dpkg-query -W -f='${Version}' daqd 2>/dev/null | clean_version)
# Narrow this pattern to your own version format, or it may match another dotted number.
PLCD_VER=$(strings /opt/plcd/plcd 2>/dev/null | grep -m1 -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' | clean_version)
TELEMETRY_VER=$(dpkg-query -W -f='${Version}' gateway 2>/dev/null | clean_version)

emit_services() {
  SEP=
  for S in "$@"; do
    OUT=$(printf '%s\n' "$P" | sudo -S -p '' service "$S" status 2>&1)
    RC=$?
    printf '%s{"name":"%s","exit_code":%d,"output":"%s"}' "$SEP" "$S" "$RC" "$(printf '%s\n' "$OUT" | json_escape)"
    SEP=,
  done
}

printf '{"connected":true,"cpu_percent":%s,%s,"disk":%s,"versions":{"daqd":"%s","plcd":"%s","telemetry":"%s"},"services":[' "$CPU" "$MEM" "$DISK" "$DAQD_VER" "$PLCD_VER" "$TELEMETRY_VER"
emit_services $SERVICES
printf '],"telemetry":['
emit_services $TELEMETRY_SERVICES
printf ']}\n'
