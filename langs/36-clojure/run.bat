@echo off
setlocal
cd /d "%~dp0"
where java >nul 2>nul || (echo Java not found. Install Java from https://adoptium.net. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
if not exist lib\clojure-*.jar (echo Clojure jars not found in lib. Use the release archive, or put clojure, spec.alpha and core.specs.alpha jars from Maven Central into lib. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
java -cp "lib/*" clojure.main calc.clj %*
