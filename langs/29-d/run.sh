#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.d -nt calc ] && command -v ldc2 >/dev/null; }; then
    { ldc2 -O -static -od=build -of=calc calc.d; } >&2 || exit 1
fi
exec ./calc "$@"
