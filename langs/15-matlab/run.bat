@echo off
setlocal
where octave-cli >nul 2>nul || (echo octave-cli not found. Install GNU Octave from https://octave.org/download and add its bin folder to PATH. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
octave-cli --quiet --no-init-file "%~dp0calc.m" %*
