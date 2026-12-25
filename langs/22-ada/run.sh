#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.adb -nt calc ] && command -v gnatmake >/dev/null; }; then
    { mkdir -p build && gnatmake -q -O2 -D build calc.adb -o calc -bargs -static -largs -static; } >&2 || exit 1
fi
exec ./calc "$@"
