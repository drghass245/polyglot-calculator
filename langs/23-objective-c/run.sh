#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.m -nt calc ] && command -v gcc >/dev/null; }; then
    { gcc -std=gnu11 -O2 -static -o calc calc.m -lobjc -lm; } >&2 || exit 1
fi
exec ./calc "$@"
