#!/bin/sh
exec tclsh "$(dirname "$0")/calc.tcl" "$@"
