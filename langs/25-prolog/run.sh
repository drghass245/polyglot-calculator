#!/bin/sh
exec swipl "$(dirname "$0")/calc.pl" "$@"
