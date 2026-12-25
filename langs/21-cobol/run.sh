#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.cob -nt calc ] && command -v cobc >/dev/null; }; then
    { cobc -x -free -O -o calc calc.cob; } >&2 || exit 1
fi
exec ./calc "$@"
