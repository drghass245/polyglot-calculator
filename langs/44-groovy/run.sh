#!/bin/sh
exec groovy "$(dirname "$0")/calc.groovy" "$@"
