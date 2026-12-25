@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  mkdir build 2>nul & fpc -Px86_64 -O2 -v0 -FEbuild -ocalc.exe calc.pas 1>&2 && move build\calc.exe . >nul || (echo Build failed. Install Free Pascal from https://www.freepascal.org/download.html, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
