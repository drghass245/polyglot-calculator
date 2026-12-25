@echo off
setlocal
where swipl >nul 2>nul || (echo swipl not found. Install SWI-Prolog from https://www.swi-prolog.org/download/stable and add its `bin` folder to PATH. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
swipl "%~dp0calc.pl" %*
