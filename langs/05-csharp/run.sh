#!/bin/sh
# Runs the prebuilt native binary; (re)builds it first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -x calc ] || { [ calc.cs -nt calc ] && command -v dotnet >/dev/null; }; then
    DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 \
        dotnet publish calc.cs -o build -p:DebugType=none >&2 && cp build/calc . || exit 1
fi
exec ./calc "$@"
