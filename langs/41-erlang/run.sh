#!/bin/sh
exec escript "$(dirname "$0")/calc.erl" "$@"
