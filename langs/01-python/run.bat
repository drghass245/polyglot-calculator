@echo off
setlocal
cd /d "%~dp0"
where python >nul 2>nul || (echo python not found. Install Python 3 from https://www.python.org. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
python "%~dp0calc.py" %*
