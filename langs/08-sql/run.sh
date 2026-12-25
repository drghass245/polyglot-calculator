#!/bin/sh
# SQL cannot read input by itself: this script only saves the input to a temporary file
# and runs calc.sql with sqlite3. All parsing and arithmetic are done in calc.sql.
cd "$(dirname "$0")" || exit 1
command -v sqlite3 >/dev/null || { echo "sqlite3 not found. Install it: sudo apt install sqlite3" >&2; exit 1; }
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
# dot-commands go through -cmd: SQLite 3.55 no longer runs them as plain arguments
calc() { sqlite3 -cmd ".parameter set :f '$tmp'" -cmd ".read calc.sql" :memory: "select 1 where 0;"; }

if [ "$1" = "--batch" ] || [ ! -t 0 ]; then
    cat > "$tmp"
    calc
    exit
fi
echo "Calculator (SQL). Type an expression, q to quit."
printf '> '
while IFS= read -r line; do
    case $(echo $line) in q|quit|exit) break ;; esac
    printf '%s\n' "$line" > "$tmp"
    calc
    printf '> '
done
