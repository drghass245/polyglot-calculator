@echo off
setlocal
set "POLY=poly"
where poly >nul 2>nul || set "POLY=PolyML"
where %POLY% >nul 2>nul || (echo Poly/ML not found. Install it from https://www.polyml.org and add it to PATH. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
%POLY% --script "%~dp0calc.sml" %*
