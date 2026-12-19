@echo off
rem Double-click to check the AI sandbox. If you ask someone for help, send them
rem the text this shows.
cd /d "%~dp0.."
call sandbox.cmd doctor
echo.
pause
