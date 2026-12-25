@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  fbc -O 2 -x calc.exe calc.bas 1>&2 || (echo Build failed. Install FreeBASIC from https://www.freebasic.net, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
