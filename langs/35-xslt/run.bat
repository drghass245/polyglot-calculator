@echo off
rem XSLT cannot read input by itself: this script only saves the input to a temporary file
rem (as a hex dump, because XML cannot hold every byte) and runs calc.xsl with Saxon-HE.
rem All parsing, checking and arithmetic are done in calc.xsl.
setlocal EnableDelayedExpansion
cd /d "%~dp0"
where java >nul 2>nul || (echo Java not found. Install Java from https://adoptium.net. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
set "jar="
for %%f in (lib\Saxon-HE*.jar lib\saxon-he*.jar) do set "jar=%%f"
if not defined jar (echo Saxon-HE not found in lib. Use the release archive, or download Saxon-HE from Maven Central into lib. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
set "tmp=%TEMP%\polyglot-calc-%RANDOM%.txt"
if /i "%~1"=="--batch" (
  findstr "^" > "%tmp%"
  call :calc
  set "rc=!errorlevel!"
  del "%tmp%" "%tmp%.hex" 2>nul
  exit /b !rc!
)
echo Calculator (XSLT). Type an expression, q to quit.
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
del "%tmp%" "%tmp%.hex" 2>nul
exit /b
:calc
rem empty input: nothing to do (certutil fails on an empty file)
for %%A in ("%tmp%") do if %%~zA==0 exit /b 0
certutil -encodehex -f "%tmp%" "%tmp%.hex" 4 >nul
java -cp "%jar%;lib/*" net.sf.saxon.Transform -it:main -xsl:calc.xsl "file=file:///%tmp:\=/%.hex"
exit /b
