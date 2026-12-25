@echo off
setlocal
cd /d "%~dp0"
rem Runs the prebuilt program; builds it first if missing (NASM + MinGW-w64; gcc is used only as the linker).
if not exist calc.exe (
  nasm -f win64 -DWINDOWS -o calc.obj calc.asm 1>&2 && gcc -nostdlib -o calc.exe calc.obj -lkernel32 -Wl,-e,start -Wl,--subsystem,console 1>&2 && del calc.obj || (echo Build failed. Install NASM from https://www.nasm.us and MinGW-w64 from https://www.msys2.org, or use the release archive with a ready calc.exe. 1>&2& (if not "%~1"=="--batch" pause) & exit /b 1)
)
calc.exe %*
