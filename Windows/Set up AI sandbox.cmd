@echo off
rem Double-click to set up (or repair) the AI sandbox. Safe to run again.
cd /d "%~dp0.."
echo Setting up the AI sandbox
echo =========================
echo.
call sandbox.cmd setup
if errorlevel 1 (
  echo.
  echo The setup did not finish. Checking what is wrong:
  echo.
  call sandbox.cmd doctor
  goto end
)
echo.
echo Next steps
echo ----------
echo 1. Copy a project folder into SHARED_WITH_AI in your user folder.
echo 2. In the Claude app: Code tab, environment selector, Add SSH connection,
echo    and enter the host name:  ai-sandbox
echo 3. Open the folder /home/ai/SHARED_WITH_AI/your-project in the app.
echo.
echo Before each session, check that it runs on "ai-sandbox", not on "Local".
if exist "%USERPROFILE%\SHARED_WITH_AI" start "" "%USERPROFILE%\SHARED_WITH_AI"
:end
echo.
pause
