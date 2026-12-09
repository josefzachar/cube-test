#!/bin/sh
# Run LÖVE without its window taking the focus (macOS): the tests, the perf
# suite, the level generator's bot / sheet, any `love .` command line.
#   tools/love_bg.sh --test
#   tools/love_bg.sh --test --test-materials
#   tools/love_bg.sh --perf lab
# The window still opens (the tests draw: canvases, the renderer) but in the
# background (`open -g`) and on the last monitor, not the main one, so it
# doesn't cover the work (LOVE_BG_DISPLAY=n for another, 1 = the main one);
# a background app (no Dock icon, it never takes the focus, not even when shown).
# An error quits LÖVE (LOVE_BG=1: main.lua), no error screen left open.
# LOVE_BG_TIMEOUT=n: it quits itself after n seconds (never pkill love: that
# closes the player's own game as well).
# Its output is printed when it is done; the exit code is 1 if a test failed
# or LÖVE hit an error.
cd "$(dirname "$0")/.." || exit 1
OUT=$(mktemp -t love_bg)
open -g -n -W -a love --env LOVE_DISPLAY="${LOVE_BG_DISPLAY:-9}" --env SDL_MAC_BACKGROUND_APP=1 --env LOVE_BG=1 --env LOVE_BG_TIMEOUT="${LOVE_BG_TIMEOUT:-}" --stdout "$OUT" --stderr "$OUT" --args "$PWD" "$@"
cat "$OUT"
STATUS=0
if grep -qE '^Error|[1-9][0-9]* failed' "$OUT"; then STATUS=1; fi
rm -f "$OUT"
exit $STATUS
