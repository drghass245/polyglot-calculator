#!/bin/sh
# Runs the prebuilt binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.asm -nt calc ] && command -v nasm >/dev/null; }; then
    { nasm -f elf64 -o calc.o calc.asm && ld -o calc calc.o && rm -f calc.o; } >&2 || exit 1
fi
exec ./calc "$@"
