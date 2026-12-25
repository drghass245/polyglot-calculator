#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.swift -nt calc ] && command -v swiftc >/dev/null; }; then
    { swiftc -O -static-stdlib -o calc calc.swift; } >&2 || exit 1
fi
exec ./calc "$@"
