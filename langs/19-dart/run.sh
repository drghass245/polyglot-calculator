#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.dart -nt calc ] && command -v dart >/dev/null; }; then
    { dart compile exe -o calc calc.dart; } >&2 || exit 1
fi
exec ./calc "$@"
