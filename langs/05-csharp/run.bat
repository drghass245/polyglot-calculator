@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing.
if not exist calc.exe (
  dotnet publish calc.cs -o build -p:DebugType=none 1>&2 && copy build\calc.exe . >nul || (echo Build failed. Install .NET 10 SDK from https://dot.net, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
