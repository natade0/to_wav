@echo off
chcp 65001 >nul
setlocal DisableDelayedExpansion

set "TO_WAV_COUNT=0"

:arg_loop
if "%~1"=="" goto :run_ps
set "TO_WAV_FILE_%TO_WAV_COUNT%=%~1"
set /a TO_WAV_COUNT+=1
shift /1
goto :arg_loop

:run_ps
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\to_wav.ps1"
set "TO_WAV_EXIT=%ERRORLEVEL%"

if not defined TO_WAV_NO_PAUSE (
	echo.
	pause
)

exit /b %TO_WAV_EXIT%
