#!/bin/sh
exec elixir "$(dirname "$0")/calc.exs" "$@"
