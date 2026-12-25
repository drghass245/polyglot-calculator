#!/bin/sh
cd "$(dirname "$0")" || exit 1
if [ -d lib ]; then
    exec java -cp "lib/*" clojure.main calc.clj "$@"
fi
exec clojure calc.clj "$@"
