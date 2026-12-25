@echo off
rem SQL cannot read input by itself: this script only saves the input to a temporary file
rem and runs calc.sql with sqlite3. All parsing and arithmetic are done in calc.sql.
setlocal EnableDelayedExpansion
cd /d "%~dp0"
where sqlite3 >nul 2>nul || (echo sqlite3 not found. Get sqlite-tools for Windows from https://sqlite.org/download.html. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
set "tmp=%TEMP%\polyglot-calc-%RANDOM%.txt"
if /i "%~1"=="--batch" (
  findstr "^" > "%tmp%"
  call :calc
  set "rc=!errorlevel!"
  del "%tmp%" 2>nul
  exit /b !rc!
)
echo Calculator (SQL). Type an expression, q to quit.
set "empty=0"
:loop
set "line="
set /p "line=> "
rem set /p cannot tell an empty line from the end of input: stop after many empty reads in a row
if not defined line (set /a empty+=1 & if !empty! geq 100 goto end) & goto loop
set "empty=0"
for /f "tokens=*" %%w in ("!line!") do set "word=%%w"
if /i "!word!"=="q" goto end
if /i "!word!"=="quit" goto end
if /i "!word!"=="exit" goto end
> "%tmp%" echo(!line!
call :calc
goto loop
:end
del "%tmp%" 2>nul
exit /b
:calc
rem dot-commands go through -cmd: SQLite 3.55 no longer runs them as plain arguments
sqlite3 -cmd ".parameter set :f '%tmp%'" -cmd ".read calc.sql" :memory: "select 1 where 0;"
exit /b
