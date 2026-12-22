@echo off
rem Usage: crane-action.bat NAME HOST SERVICE ACTION OUTPUT_FILE
rem Runs one of the fixed scripts in the actions folder on one crane.
setlocal EnableExtensions
cd /d "%~dp0"
set "NAME=%~1"
set "HOST=%~2"
set "SCRIPT=actions\%~3-%~4.sh"
set "OUT=%~5"
call "%~dp0crane-env.bat" >nul
if errorlevel 1 exit /b 1
if not exist logs mkdir logs
set "T=%TEMP%\crane_%NAME%_%RANDOM%"

if not "%~3-%~4"=="telemetry-restart" goto :script_ready
copy /b /y "actions\telemetry-wrap-head.sh"+"actions\telemetry_restart.sh"+"actions\telemetry-wrap-tail.sh" "%T%.sh" >nul
set "SCRIPT=%T%.sh"
:script_ready
if not exist "%SCRIPT%" exit /b 1

cmd /v:on /c "echo(!CRANE_PW!"| "%PLINK%" -ssh -batch -T %NOSPOOF% -l %SSH_USER% %AUTH% -m "%SCRIPT%" %HOST% >"%T%.out" 2>"%T%.err"

findstr /b "{" "%T%.out" >"%OUT%"
for %%f in ("%OUT%") do set "SIZE=%%~zf"
if not "%SIZE%"=="0" goto :cleanup

set "CODE=other"
findstr /i /c:"access denied" /c:"not accepted" "%T%.err" >nul && set "CODE=login"
findstr /i /c:"security breach" /c:"does not match" "%T%.err" >nul && set "CODE=hostkey"
findstr /i /c:"network error" "%T%.err" >nul && set "CODE=network"
copy /y "%T%.err" "logs\%NAME%.txt" >nul
>"%OUT%" echo {"ok":false,"error_code":"%CODE%"}

:cleanup
del /q "%T%.out" "%T%.err" "%T%.sh" 2>nul
exit /b 0
