@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  swiftc -O -static-stdlib -o calc.exe calc.swift 1>&2 || (echo Build failed. Install Swift from https://swift.org/install, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
