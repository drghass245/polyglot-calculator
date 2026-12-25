#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.rs -nt calc ] && command -v rustc >/dev/null; }; then
    rustc -O -C target-feature=+crt-static -o calc calc.rs >&2 || exit 1
fi
exec ./calc "$@"
