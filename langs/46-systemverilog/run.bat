@echo off
setlocal
cd /d "%~dp0"
where vvp >nul 2>nul || (echo Icarus Verilog not found. Install it from https://bleyer.org/icarus or https://www.msys2.org. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
if not exist calc.vvp (iverilog -g2012 -o calc.vvp calc.sv 1>&2 || (echo Build failed. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1))
set "FLAG="
if /i "%~1"=="--batch" set "FLAG=+batch"
vvp -n calc.vvp %FLAG%
