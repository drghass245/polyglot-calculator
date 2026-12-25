@echo off
setlocal
where elixir >nul 2>nul || (echo elixir not found. Install Elixir from https://elixir-lang.org/install.html. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
elixir "%~dp0calc.exs" %*
