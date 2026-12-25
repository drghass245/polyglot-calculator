@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  gcc -std=gnu11 -O2 -o calc.exe calc.m -lobjc 1>&2 || (echo Build failed. Install MinGW-w64 gcc with Objective-C https://www.msys2.org, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
