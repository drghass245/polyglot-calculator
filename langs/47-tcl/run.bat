@echo off
setlocal
where tclsh >nul 2>nul || (echo tclsh not found. Install Tcl, e.g. from https://www.magicsplat.com/tcl-installer or https://www.tcl-lang.org/software/tcltk. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
tclsh "%~dp0calc.tcl" %*
