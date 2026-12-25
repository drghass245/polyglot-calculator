@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  dart compile exe -o calc.exe calc.dart 1>&2 || (echo Build failed. Install Dart SDK from https://dart.dev/get-dart, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
