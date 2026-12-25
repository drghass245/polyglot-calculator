#!/bin/sh
# Runs the prebuilt program; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.cr -nt calc ] && command -v crystal >/dev/null; }; then
    crystal build --release --no-debug --static -o calc calc.cr >&2 || exit 1
fi
exec ./calc "$@"
