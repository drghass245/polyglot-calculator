#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.cpp -nt calc ] && command -v g++ >/dev/null; }; then
    g++ -O2 -static -o calc calc.cpp >&2 || exit 1
fi
exec ./calc "$@"
