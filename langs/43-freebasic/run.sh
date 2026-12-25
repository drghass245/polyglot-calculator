#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.bas -nt calc ] && command -v fbc >/dev/null; }; then
    fbc -O 2 -static -x calc calc.bas >&2 || exit 1
fi
exec ./calc "$@"
