#!/bin/sh
exec Rscript --vanilla "$(dirname "$0")/calc.R" "$@"
