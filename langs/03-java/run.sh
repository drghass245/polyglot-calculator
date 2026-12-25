#!/bin/sh
# Runs the prebuilt classes; (re)compiles first if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -f Calc.class ] || { [ Calc.java -nt Calc.class ] && command -v javac >/dev/null; }; then
    javac Calc.java >&2 || exit 1
fi
exec java --enable-native-access=ALL-UNNAMED -cp . Calc "$@"
