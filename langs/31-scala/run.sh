#!/bin/sh
# Runs the compiled classes with the Scala library jars in lib/; rebuilds if missing or older than the source.
cd "$(dirname "$0")" || exit 1
if [ ! -f classes/Calc.class ] || { [ calc.scala -nt classes/Calc.class ] && command -v scalac >/dev/null; }; then
    scala_home=$(dirname "$(dirname "$(readlink -f "$(command -v scalac)")")")
    { mkdir -p classes lib && scalac -d classes calc.scala && \
      find "$scala_home" \( -name 'scala3-library_3-*.jar' -o -name 'scala-library-*.jar' \) \
        -exec cp {} lib/ \; ; } >&2 || exit 1
fi
exec java -cp "classes:lib/*" Calc "$@"
