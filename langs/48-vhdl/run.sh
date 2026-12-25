#!/bin/sh
# Analyzes the design with GHDL if needed, then runs it (--batch sets the BATCH generic).
cd "$(dirname "$0")" || exit 1
mkdir -p build
if [ ! -f build/work-obj08.cf ] || [ calc.vhd -nt build/work-obj08.cf ]; then
    ghdl -a --std=08 --workdir=build calc.vhd >&2 || exit 1
fi
ghdl -e --std=08 --workdir=build calc >&2 || exit 1   # elaborate (needed by the gcc/llvm backends)
gen=; [ "$1" = --batch ] && gen=-gBATCH=true
exec ghdl -r --std=08 --workdir=build calc $gen
