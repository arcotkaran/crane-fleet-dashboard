@echo off
rem Usage: vision-check.bat NAME HOST OUTPUT_FILE
rem Logs in to a crane's Vision PC as visionops, runs vision-check.sh there
rem (read-only), and writes one JSON result.
setlocal EnableExtensions
cd /d "%~dp0"
set "NAME=%~1"
set "HOST=%~2"
set "OUT=%~3"
call "%~dp0crane-env.bat" >nul
if errorlevel 1 exit /b 1
call "%~dp0vision-env.bat"
if errorlevel 1 goto :no_password
if not exist logs mkdir logs
set "T=%TEMP%\crane_%NAME%_vis_%RANDOM%"

call :ssh
findstr /c:"not cached" "%T%.err" >nul
if errorlevel 1 goto :ssh_done
rem First contact only: accept a key PuTTY has never seen.
rem A key that has CHANGED reports differently and stays an error.
echo y| "%PLINK%" -ssh -T %NOSPOOF% -l %VIS_USER% %VIS_AUTH% %HOST% exit >nul 2>nul
call :ssh
:ssh_done

findstr /b "{" "%T%.out" >"%OUT%"
for %%f in ("%OUT%") do set "SIZE=%%~zf"
if not "%SIZE%"=="0" goto :cleanup

set "CODE=other"
findstr /i /c:"access denied" /c:"not accepted" "%T%.err" >nul && set "CODE=login"
findstr /i /c:"security breach" /c:"does not match" "%T%.err" >nul && set "CODE=hostkey"
findstr /i /c:"network error" "%T%.err" >nul && set "CODE=network"
copy /y "%T%.err" "logs\%NAME%-vision.txt" >nul
>"%OUT%" echo {"connected":false,"error_code":"%CODE%"}
goto :cleanup

:no_password
>"%OUT%" echo {"connected":false,"error_code":"nopassword"}
exit /b 0

:cleanup
del /q "%T%.out" "%T%.err" 2>nul
exit /b 0

:ssh
"%PLINK%" -ssh -batch -T %NOSPOOF% -l %VIS_USER% %VIS_AUTH% -m vision-check.sh %HOST% <nul >"%T%.out" 2>"%T%.err"
exit /b 0
