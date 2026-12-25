@echo off
setlocal
cd /d "%~dp0"
where node >nul 2>nul || (echo node not found. Install Node.js from https://nodejs.org. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
if not exist calc.js (
  call tsc --target es2022 --strict --noEmitOnError --outDir . calc.ts 1>&2 || (echo Build failed. Install TypeScript: npm install -g typescript, or use the release archive with a ready calc.js. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
node calc.js %*
