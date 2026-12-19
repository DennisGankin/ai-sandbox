@echo off
rem Starts sandbox.ps1 without changing any Windows setting.
rem The execution policy is relaxed for this one run only.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0sandbox.ps1" %*
exit /b %ERRORLEVEL%
