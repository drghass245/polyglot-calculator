#!/bin/sh
LUA=$(command -v lua5.4 || command -v lua) || { echo "lua not found. Install Lua 5.4 (Debian/Ubuntu: sudo apt install lua5.4)." >&2; exit 1; }
exec "$LUA" "$(dirname "$0")/calc.lua" "$@"
