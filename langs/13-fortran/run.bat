@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  gfortran -O2 -static -o calc.exe calc.f90 1>&2 || (echo Build failed. Install MinGW-w64 gfortran from https://www.msys2.org, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
