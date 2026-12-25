@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  call :build || (echo Build failed. Install OCaml from https://ocaml.org/install, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
exit /b
:build
mkdir build 2>nul
copy calc.ml build\ >nul
pushd build
ocamlopt -I +unix unix.cmxa calc.ml -o ..\calc.exe 1>&2
popd
if not exist calc.exe exit /b 1
