#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.ml -nt calc ] && command -v ocamlopt >/dev/null; }; then
    ( mkdir -p build && cp calc.ml build/ && cd build && ocamlopt -I +unix unix.cmxa -ccopt -static calc.ml -o ../calc ) >&2 || exit 1
fi
exec ./calc "$@"
