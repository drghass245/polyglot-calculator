@echo off
setlocal
where lua >nul 2>nul || (echo lua not found. Install Lua for Windows binaries from https://luabinaries.sourceforge.net - official binaries linked from lua.org - and add it to PATH. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
lua "%~dp0calc.lua" %*
