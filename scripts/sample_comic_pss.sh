#!/usr/bin/env bash
# Run separately at the shelf, during continuous reading, during fast jumps,
# and after leaving the reader. Set ANDROID_SERIAL when multiple devices exist.
set -euo pipefail
adb=${ADB:-adb}
count=${1:-30}
interval=${2:-2}
[[ "$count" =~ ^[1-9][0-9]*$ && "$interval" =~ ^[0-9]+$ ]] || exit 2
"$adb" get-state >/dev/null
printf 'unix_s,pid,pss_kib\n'
for ((i=0; i<count; i++)); do
  pid=$("$adb" shell pidof -s com.fqapp.fqapp | tr -d '\r') || {
    echo 'Start the app before sampling.' >&2
    exit 1
  }
  [[ "$pid" =~ ^[0-9]+$ ]] || exit 1
  pss=$("$adb" shell dumpsys meminfo "$pid" | awk '
    $1=="TOTAL" && $2=="PSS:" {total=$3}
    $1=="TOTAL" && $2 ~ /^[0-9]+$/ {legacy=$2}
    END {print (total ? total : legacy)}' | tr -d '\r')
  [[ "$pss" =~ ^[1-9][0-9]*$ ]] || { echo 'Missing TOTAL PSS' >&2; exit 1; }
  printf '%s,%s,%s\n' "$(date +%s)" "$pid" "$pss"
  if ((i+1<count)); then sleep "$interval"; fi
done
