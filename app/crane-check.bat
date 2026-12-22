@echo off
rem Usage: crane-check.bat NAME HOST MODE OUTPUT_FILE
rem MODE "full" pings the crane first. MODE "noping" skips the ping, because the
rem page already pinged every crane at once. Then runs remote-check.sh on the crane
rem and writes one JSON result.
setlocal EnableExtensions
cd /d "%~dp0"
set "NAME=%~1"
set "HOST=%~2"
set "MODE=%~3"
set "OUT=%~4"
call "%~dp0crane-env.bat" >nul
if errorlevel 1 exit /b 1
if not exist logs mkdir logs
set "T=%TEMP%\crane_%NAME%_%RANDOM%"

set "PINGJSON=null"
if /i "%MODE%"=="noping" goto :ping_done
ping -n 4 -w 1000 %HOST% >"%T%.ping"
for /f %%n in ('find /c "TTL=" ^<"%T%.ping"') do set "RECV=%%n"
set "AVG=null"
if "%RECV%"=="0" goto :ping_json
for /f "tokens=4 delims==" %%a in ('findstr /c:"Average" "%T%.ping"') do set "AVG=%%a"
set "AVG=%AVG: =%"
set "AVG=%AVG:ms=%"
:ping_json
set "PINGJSON={"sent":4,"received":%RECV%,"avg_ms":%AVG%}"
:ping_done

call :ssh
findstr /c:"not cached" "%T%.err" >nul
if errorlevel 1 goto :ssh_done
rem First contact only: accept a key PuTTY has never seen.
rem A key that has CHANGED reports differently and stays an error.
echo y| "%PLINK%" -ssh -T %NOSPOOF% -l %SSH_USER% %AUTH% %HOST% exit >nul 2>nul
call :ssh
:ssh_done

>"%OUT%" echo {"ping":%PINGJSON%,"status":
findstr /b "{" "%T%.out" >"%T%.json"
for %%f in ("%T%.json") do set "SIZE=%%~zf"
if "%SIZE%"=="0" goto :ssh_failed
type "%T%.json" >>"%OUT%"
>>"%OUT%" echo }
goto :cleanup

:ssh_failed
set "CODE=other"
findstr /i /c:"access denied" /c:"not accepted" "%T%.err" >nul && set "CODE=login"
findstr /i /c:"security breach" /c:"does not match" "%T%.err" >nul && set "CODE=hostkey"
findstr /i /c:"network error" "%T%.err" >nul && set "CODE=network"
copy /y "%T%.err" "logs\%NAME%.txt" >nul
>>"%OUT%" echo {"connected":false,"error_code":"%CODE%"}}

:cleanup
del /q "%T%.ping" "%T%.out" "%T%.err" "%T%.json" 2>nul
exit /b 0

:ssh
cmd /v:on /c "echo(!CRANE_PW!"| "%PLINK%" -ssh -batch -T %NOSPOOF% -l %SSH_USER% %AUTH% -m remote-check.sh %HOST% >"%T%.out" 2>"%T%.err"
exit /b 0
