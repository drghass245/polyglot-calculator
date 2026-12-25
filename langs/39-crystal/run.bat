@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  crystal build --release --no-debug --static -o calc.exe calc.cr 1>&2 || (echo Build failed. Install Crystal from https://crystal-lang.org/install, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
