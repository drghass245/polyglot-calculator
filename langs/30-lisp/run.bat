@echo off
setlocal
where sbcl >nul 2>nul || (echo sbcl not found. Install SBCL from https://www.sbcl.org/platform-table.html. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
sbcl --script "%~dp0calc.lisp" %*
