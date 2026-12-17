@echo off
setlocal
set "VS_DEV_CMD=%~1\Common7\Tools\VsDevCmd.bat"
if not exist "%VS_DEV_CMD%" exit /b 1
call "%VS_DEV_CMD%" -arch=amd64 -host_arch=amd64 >nul
if errorlevel 1 exit /b %errorlevel%
set "PATH=%PATH%;%~2"
cd /d "%~4"
if errorlevel 1 exit /b %errorlevel%
if /I "%~5"=="Debug" (
  "%~3" build --locked --lib --target x86_64-pc-windows-msvc --target-dir target
) else (
  "%~3" build --locked --lib --target x86_64-pc-windows-msvc --target-dir target --release
)
exit /b %errorlevel%
