#!/bin/sh
# crane-action.bat joins this file + telemetry_restart.sh + telemetry-wrap-tail.sh, then runs the
# result ON THE CRANE, so telemetry_restart.sh itself is used unchanged, as root through sudo.
# Keep line endings as LF.
IFS= read -r P
# The password arrives from Windows with a trailing carriage return; sudo must not see it.
P=$(printf '%s' "$P" | tr -d '\r')
export LC_ALL=C
S=$(mktemp)
O=$(mktemp)
cat >"$S" <<'CRANE_TELEMETRY_SCRIPT_END'
