@echo off
setlocal
where escript >nul 2>nul || (echo escript not found. Install Erlang/OTP from https://www.erlang.org/downloads. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
escript "%~dp0calc.erl" %*
