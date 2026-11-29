@echo off
setlocal
if defined VAPOR_PYTHON goto run
set "VAPOR_PYTHON=D:\AMD\2025.1\tps\win64\python-3.13.0\python.exe"
if not exist "%VAPOR_PYTHON%" set "VAPOR_PYTHON=python"
:run
"%VAPOR_PYTHON%" "%~dp0u2_update\update.py" %*
exit /b %ERRORLEVEL%
