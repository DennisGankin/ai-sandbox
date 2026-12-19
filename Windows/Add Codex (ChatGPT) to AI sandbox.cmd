@echo off
rem Double-click to install Codex inside the AI sandbox and sign in, so that
rem the ChatGPT app can use the sandbox. Only needed for ChatGPT / Codex.
cd /d "%~dp0.."
call sandbox.cmd codex
echo.
pause
