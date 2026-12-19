@echo off
rem Double-click to remove the AI sandbox. The folder SHARED_WITH_AI is kept.
cd /d "%~dp0.."
echo This removes the AI sandbox and everything installed inside it.
echo Your folder SHARED_WITH_AI is kept.
echo.
set /p answer=Type yes and press Enter to remove it: 
if /i not "%answer%"=="yes" (
  echo Nothing was removed.
  goto end
)
call sandbox.cmd uninstall
:end
echo.
pause
