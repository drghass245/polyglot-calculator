@echo off
setlocal
where wasmtime >nul 2>nul || (echo wasmtime not found. Install it from https://wasmtime.dev. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
wasmtime run "%~dp0calc.wat" %*
