#!/bin/sh
# Copy the frame profiler's spike log (src/perf.lua) off a phone / iPad.
#   tools/pull_perf_log.sh [device-id]   (default: the iPhone)
# The log is perf_spikes.log in LÖVE's save directory inside the app's data
# container; this finds it there and copies it to ./perf_spikes-<device>.log
set -e
DEVICE=${1:-2FEA393E-CBD4-5DC0-B185-2C1CB8E86363}
APP=com.josefzachar.squaregolf
SRC=$(xcrun devicectl device info files --device "$DEVICE" --domain-type appDataContainer \
        --domain-identifier "$APP" 2>/dev/null | grep -o '[^ ]*perf_spikes\.log' | head -1)
if [ -z "$SRC" ]; then
    echo "perf_spikes.log not found in $APP's data container (no spikes yet, or the app was never run)" >&2
    exit 1
fi
OUT="perf_spikes-$DEVICE.log"
xcrun devicectl device copy from --device "$DEVICE" --domain-type appDataContainer \
    --domain-identifier "$APP" --source "$SRC" --destination "$OUT"
echo "$OUT"
tail -20 "$OUT"
