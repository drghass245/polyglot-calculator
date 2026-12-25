#!/bin/sh
exec octave-cli --quiet --no-init-file "$(dirname "$0")/calc.m" "$@"
