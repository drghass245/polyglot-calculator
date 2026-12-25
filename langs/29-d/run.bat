@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  ldc2 -O -od=build -of=calc.exe calc.d 1>&2 || (echo Build failed. Install LDC from https://github.com/ldc-developers/ldc/releases, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
