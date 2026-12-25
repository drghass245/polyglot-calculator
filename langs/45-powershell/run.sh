#!/bin/sh
exec pwsh -NoProfile -File "$(dirname "$0")/calc.ps1" "$@"
