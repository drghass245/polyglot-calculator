@echo off
setlocal
cd /d "%~dp0"
where java >nul 2>nul || (echo Java not found. Install Java from https://adoptium.net. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
if not exist classes\Calc.class (
  call :build || (echo Build failed. Install Scala 3 from https://www.scala-lang.org/download, or use the release archive with ready classes. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
java -cp "classes;lib/*" Calc %*
exit /b
:build
for %%i in (scalac.bat) do set "SCALA_HOME=%%~dp$PATH:i.."
mkdir classes 2>nul & mkdir lib 2>nul
call scalac -d classes calc.scala 1>&2 || exit /b 1
for /r "%SCALA_HOME%" %%f in (scala3-library_3-*.jar scala-library-*.jar) do copy "%%f" lib\ >nul
