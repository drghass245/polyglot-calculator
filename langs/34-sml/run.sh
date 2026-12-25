#!/bin/sh
exec poly --script "$(dirname "$0")/calc.sml" "$@"
