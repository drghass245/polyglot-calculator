@echo off
setlocal
cd /d "%~dp0"
where java >nul 2>nul || (echo Java not found. Install Java 22+ from https://adoptium.net. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
if not exist Calc.class (
  javac Calc.java 1>&2 || (echo Build failed. Install a JDK 22+ from https://adoptium.net, or use the release archive. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
java --enable-native-access=ALL-UNNAMED -cp . Calc %*
