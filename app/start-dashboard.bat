@echo off
rem Starts the crane dashboard on this server. Close the window to stop it.
powershell -NoProfile -File "%~dp0server.ps1"
pause
