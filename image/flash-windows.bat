@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
where python >nul 2>nul
if errorlevel 1 (
    echo ERROR: Python 3 is required on PATH. Install Python 3 from python.org or Microsoft Store.
    pause
    exit /b 1
)
if "%~1"=="" (
    python -X utf8 "%SCRIPT_DIR%flash.py" "%SCRIPT_DIR%"
) else (
    python -X utf8 "%SCRIPT_DIR%flash.py" %*
)
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
    echo.
    echo Flasher exited with code %RC%.
)
pause
exit /b %RC%
