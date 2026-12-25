#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.hs -nt calc ] && command -v ghc >/dev/null; }; then
    { ghc -O -v0 -static -optl-static -optl-pthread -outputdir build -o calc calc.hs; } >&2 || exit 1
fi
exec ./calc "$@"
