@echo off
setlocal
where pwsh >nul 2>nul || (echo pwsh not found. Install PowerShell 7 from https://aka.ms/powershell. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0calc.ps1" %*
