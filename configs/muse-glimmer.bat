@echo off
chcp 65001 >nul
title Muse Glimmer 1.5 30B - close this window to stop the server
set "PS1=%~dp0muse-glimmer.ps1"

if not exist "%PS1%" goto missing
if "%~1"=="" goto launch_default
if /i "%~1"=="start" goto launch_args
if /i "%~1"=="launch" goto launch_args
if /i "%~1"=="stop" goto passthrough
if /i "%~1"=="status" goto passthrough
if /i "%~1"=="restart" goto restart_args
echo Usage: muse-glimmer.bat [start^|stop^|restart^|status^|launch] [-NoVision]
exit /b 1

:missing
echo Cannot find muse-glimmer.ps1 next to this bat.
pause
exit /b 1

:launch_default
echo Starting Muse Glimmer 1.5 30B. Keep this window open while using the server.
echo Closing this window stops the server.
echo.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%PS1%" launch
goto ended

:launch_args
echo Starting Muse Glimmer 1.5 30B. Keep this window open while using the server.
echo Closing this window stops the server.
echo.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%PS1%" launch %2 %3 %4 %5 %6
goto ended

:restart_args
pwsh -NoProfile -ExecutionPolicy Bypass -File "%PS1%" stop
pwsh -NoProfile -ExecutionPolicy Bypass -File "%PS1%" launch %2 %3 %4 %5 %6
goto ended

:passthrough
pwsh -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
exit /b %errorlevel%

:ended
echo.
echo Server stopped. Press any key to close this window...
pause >nul
exit /b 0