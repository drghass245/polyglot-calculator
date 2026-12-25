@echo off
setlocal
cd /d "%~dp0"
where node >nul 2>nul || (echo node not found. Install Node.js from https://nodejs.org. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
node "%~dp0calc.js" %*
