@echo off
setlocal
where Rscript >nul 2>nul || (echo Rscript not found. Install R from https://cran.r-project.org and add its bin folder to PATH. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
Rscript --vanilla "%~dp0calc.R" %*
