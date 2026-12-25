#!/bin/sh
exec wasmtime run "$(dirname "$0")/calc.wat" "$@"
