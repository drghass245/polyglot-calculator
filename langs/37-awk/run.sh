#!/bin/sh
exec gawk -b -f "$(dirname "$0")/calc.awk" "$@"
