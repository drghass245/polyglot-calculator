#!/bin/sh
# XSLT cannot read input by itself: this script only saves the input to a temporary file
# (as a hex dump, because XML cannot hold every byte) and runs calc.xsl with Saxon-HE.
# All parsing, checking and arithmetic are done in calc.xsl.
cd "$(dirname "$0")" || exit 1
jar=$(ls lib/Saxon-HE*.jar lib/saxon-he*.jar /usr/share/java/Saxon-HE.jar 2>/dev/null | head -1)
[ -n "$jar" ] || { echo "Saxon-HE not found. Install it: sudo apt install libsaxonhe-java" >&2; exit 1; }
tmp=$(mktemp)
trap 'rm -f "$tmp" "$tmp.hex"' EXIT
calc() {
    od -An -v -tx1 "$tmp" > "$tmp.hex"
    java -cp "$jar:/usr/share/java/*" net.sf.saxon.Transform -it:main -xsl:calc.xsl file="file://$tmp.hex"
}

if [ "$1" = "--batch" ] || [ ! -t 0 ]; then
    cat > "$tmp"
    calc
    exit
fi
echo "Calculator (XSLT). Type an expression, q to quit."
printf '> '
while IFS= read -r line; do
    case $(echo $line) in q|quit|exit) break ;; esac
    printf '%s\n' "$line" > "$tmp"
    calc
    printf '> '
done
