@echo off
setlocal
rem Uses Git for Windows (Git Bash); the bash in System32 would be WSL.
set "SHELL_EXE=%ProgramFiles%\Git\bin\bash.exe"
if not exist "%SHELL_EXE%" set "SHELL_EXE=bash"
if "%SHELL_EXE%"=="bash" (where bash >nul 2>nul || (echo bash not found. Install Git for Windows from https://git-scm.com/download/win. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1))
"%SHELL_EXE%" "%~dp0calc.bash" %*
