@echo off
rem Usage: vision-action.bat NAME HOST ACTION OUTPUT_FILE
rem Runs actions\vision-ACTION.sh on a crane's Vision PC as visionops.
setlocal EnableExtensions
cd /d "%~dp0"
set "NAME=%~1"
set "HOST=%~2"
set "SCRIPT=actions\vision-%~3.sh"
set "OUT=%~4"
if not exist "%SCRIPT%" exit /b 1
call "%~dp0crane-env.bat" >nul
if errorlevel 1 exit /b 1
call "%~dp0vision-env.bat"
if errorlevel 1 goto :no_password
if not exist logs mkdir logs
set "T=%TEMP%\crane_%NAME%_visact_%RANDOM%"

"%PLINK%" -ssh -batch -T %NOSPOOF% -l %VIS_USER% %VIS_AUTH% -m "%SCRIPT%" %HOST% <nul >"%T%.out" 2>"%T%.err"

findstr /b "{" "%T%.out" >"%OUT%"
for %%f in ("%OUT%") do set "SIZE=%%~zf"
if not "%SIZE%"=="0" goto :cleanup

set "CODE=other"
findstr /i /c:"access denied" /c:"not accepted" "%T%.err" >nul && set "CODE=login"
findstr /i /c:"security breach" /c:"does not match" "%T%.err" >nul && set "CODE=hostkey"
findstr /i /c:"network error" "%T%.err" >nul && set "CODE=network"
copy /y "%T%.err" "logs\%NAME%-vision.txt" >nul
>"%OUT%" echo {"ok":false,"error_code":"%CODE%"}
goto :cleanup

:no_password
>"%OUT%" echo {"ok":false,"error_code":"nopassword"}
exit /b 0

:cleanup
del /q "%T%.out" "%T%.err" 2>nul
exit /b 0
