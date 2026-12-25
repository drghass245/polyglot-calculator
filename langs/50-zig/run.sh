#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.zig -nt calc ] && command -v zig >/dev/null; }; then
    zig build-exe -O ReleaseSafe -femit-bin=calc calc.zig >&2 && rm -f calc.o || exit 1
fi
exec ./calc "$@"
