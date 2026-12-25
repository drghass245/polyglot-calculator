#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ -n "$(find . -name '*.go' -newer calc)" ] && command -v go >/dev/null; }; then
    go build -o calc . >&2 || exit 1
fi
exec ./calc "$@"
