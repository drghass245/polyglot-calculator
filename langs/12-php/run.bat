@echo off
setlocal
where php >nul 2>nul || (echo php not found. Install PHP from https://windows.php.net/download and add it to PATH. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
php "%~dp0calc.php" %*
