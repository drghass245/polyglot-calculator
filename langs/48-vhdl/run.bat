@echo off
setlocal
cd /d "%~dp0"
where ghdl >nul 2>nul || (echo ghdl not found. Install GHDL from https://github.com/ghdl/ghdl/releases. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
mkdir build 2>nul
if not exist build\work-obj08.cf (ghdl -a --std=08 --workdir=build calc.vhd 1>&2 || (echo Analysis failed. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1))
ghdl -e --std=08 --workdir=build calc 1>&2 || (echo Elaboration failed. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
set "GEN="
if /i "%~1"=="--batch" set "GEN=-gBATCH=true"
ghdl -r --std=08 --workdir=build calc %GEN%
