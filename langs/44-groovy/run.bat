@echo off
setlocal
where groovy >nul 2>nul || (echo groovy not found. Install Groovy from https://groovy.apache.org/download.html and add its bin folder to PATH. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
groovy "%~dp0calc.groovy" %*
