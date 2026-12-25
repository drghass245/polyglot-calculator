@echo off
setlocal
set "AWK_EXE=gawk"
where gawk >nul 2>nul || set "AWK_EXE=%ProgramFiles%\Git\usr\bin\gawk.exe"
if not "%AWK_EXE%"=="gawk" if not exist "%AWK_EXE%" (echo gawk not found. Install Git for Windows from https://git-scm.com/download/win. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
"%AWK_EXE%" -b -f "%~dp0calc.awk" %*
