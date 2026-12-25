#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.f90 -nt calc ] && command -v gfortran >/dev/null; }; then
    gfortran -O2 -static -o calc calc.f90 >&2 && rm -f calc.mod || exit 1
fi
exec ./calc "$@"
