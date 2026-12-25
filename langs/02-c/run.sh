#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.c -nt calc ] && command -v gcc >/dev/null; }; then
    gcc -O2 -static -o calc calc.c -lm >&2 || exit 1
fi
exec ./calc "$@"
