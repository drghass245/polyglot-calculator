#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.pas -nt calc ] && command -v fpc >/dev/null; }; then
    { mkdir -p build && fpc -O2 -v0 -FEbuild -ocalc calc.pas && mv build/calc .; } >&2 || exit 1
fi
exec ./calc "$@"
