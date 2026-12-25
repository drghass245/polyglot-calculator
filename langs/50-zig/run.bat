@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  zig build-exe -O ReleaseSafe -femit-bin=calc.exe calc.zig 1>&2 || (echo Build failed. Install Zig from https://ziglang.org/download, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
