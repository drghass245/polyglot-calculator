#!/bin/sh
# Runs the compiled calc.js; recompiles it first if missing or older than calc.ts.
cd "$(dirname "$0")" || exit 1
if [ ! -f calc.js ] || { [ calc.ts -nt calc.js ] && command -v tsc >/dev/null; }; then
    tsc --target es2022 --strict --noEmitOnError --outDir . calc.ts >&2 || exit 1
fi
exec node calc.js "$@"
