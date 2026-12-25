@echo off
setlocal
where julia >nul 2>nul || (echo julia not found. Install Julia from https://julialang.org/downloads or juliaup. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
julia --startup-file=no "%~dp0calc.jl" %*
