@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  ghc -O -v0 -outputdir build -o calc.exe calc.hs 1>&2 || (echo Build failed. Install GHC via GHCup from https://www.haskell.org/ghcup, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
