@echo off
rem Vision PC login settings, called after crane-env.bat by the vision batch files.
rem The password is typed in when the dashboard starts and is passed in the VIS_PW
rem environment variable. It is never written to a file.
rem Sets VIS_USER and VIS_AUTH. Returns 2 if no Vision password was entered.
set "VIS_USER=visionops"
if not defined VIS_PW exit /b 2
set VIS_AUTH=-pw "%VIS_PW%"
exit /b 0
