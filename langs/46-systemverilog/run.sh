#!/bin/sh
# Compiles with Icarus Verilog if needed, then runs the simulation (--batch becomes +batch).
cd "$(dirname "$0")" || exit 1
if [ ! -f calc.vvp ] || { [ calc.sv -nt calc.vvp ] && command -v iverilog >/dev/null; }; then
    iverilog -g2012 -o calc.vvp calc.sv >&2 || exit 1
fi
flag=; [ "$1" = --batch ] && flag=+batch
exec vvp -n calc.vvp $flag
