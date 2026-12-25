@echo off
setlocal
where perl >nul 2>nul || (echo perl not found. Install Strawberry Perl from https://strawberryperl.com. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
perl "%~dp0calc.pl" %*
