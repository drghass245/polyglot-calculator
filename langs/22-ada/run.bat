@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  mkdir build 2>nul & gnatmake -q -O2 -D build calc.adb -o calc.exe 1>&2 || (echo Build failed. Install GNAT via Alire from https://alire.ada.dev, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
