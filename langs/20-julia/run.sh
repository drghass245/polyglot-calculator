#!/bin/sh
# julia from PATH, or from the default juliaup location
JULIA=$(command -v julia || echo "$HOME/.juliaup/bin/julia")
exec "$JULIA" --startup-file=no "$(dirname "$0")/calc.jl" "$@"
