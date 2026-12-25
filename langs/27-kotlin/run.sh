#!/bin/sh
# Runs the prebuilt calc.jar (Kotlin runtime included); rebuilds it if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -f calc.jar ] || { [ calc.kt -nt calc.jar ] && command -v kotlinc >/dev/null; }; then
    kotlinc calc.kt -include-runtime -d calc.jar 2>&1 | grep -v '^warning' >&2
    [ -f calc.jar ] || exit 1
fi
exec java -jar calc.jar "$@"
