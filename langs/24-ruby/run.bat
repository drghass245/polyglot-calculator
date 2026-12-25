@echo off
setlocal
where ruby >nul 2>nul || (echo ruby not found. Install Ruby from https://rubyinstaller.org. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
ruby "%~dp0calc.rb" %*
