@echo off
setlocal
cd /d "%~dp0"
where java >nul 2>nul || (echo Java not found. Install Java from https://adoptium.net. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
if not exist calc.jar (
  call kotlinc calc.kt -include-runtime -d calc.jar 1>&2 || (echo Build failed. Install Kotlin from https://kotlinlang.org, or use the release archive with a ready calc.jar. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
java -jar calc.jar %*
