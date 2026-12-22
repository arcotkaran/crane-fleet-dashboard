@echo off
rem Usage: ping-all.bat OUTPUT_FILE
rem Pings every crane in cranes.csv at the same time and writes one JSON object,
rem keyed by crane name. Takes about as long as pinging one crane.
setlocal EnableExtensions
if "%~1"=="__one__" goto :one
cd /d "%~dp0"
set "OUT=%~1"
set "D=%TEMP%\crane_ping_%RANDOM%%RANDOM%"
mkdir "%D%"

set TOTAL=0
for /f "usebackq tokens=1-3 delims=," %%a in ("cranes.csv") do (
  set /a TOTAL+=1
  start "" /b cmd /c call "%~f0" __one__ %%a %%c "%D%"
)

rem Wait until every ping has finished, at most about 30 seconds.
set WAITED=0
:wait
set COUNT=0
for %%f in ("%D%\*.done") do set /a COUNT+=1
if %COUNT% GEQ %TOTAL% goto :collect
set /a WAITED+=1
if %WAITED% GEQ 30 goto :collect
ping -n 2 127.0.0.1 >nul
goto :wait

:collect
>"%OUT%" echo {
for /f "usebackq tokens=1-3 delims=," %%a in ("cranes.csv") do call :emit %%a
>>"%OUT%" echo "_":0}
rd /s /q "%D%" 2>nul
exit /b 0

:emit
set "RECV=0"
set "AVG=null"
if not exist "%D%\%1.done" goto :emit_write
for /f %%n in ('find /c "TTL=" ^<"%D%\%1.done"') do set "RECV=%%n"
if "%RECV%"=="0" goto :emit_write
for /f "tokens=4 delims==" %%x in ('findstr /c:"Average" "%D%\%1.done"') do set "AVG=%%x"
set "AVG=%AVG: =%"
set "AVG=%AVG:ms=%"
:emit_write
>>"%OUT%" echo "%1":{"sent":4,"received":%RECV%,"avg_ms":%AVG%},
exit /b 0

:one
rem One background ping: NAME HOST FOLDER. Renamed to .done only once complete.
ping -n 4 -w 1000 %~3 >"%~4\%~2.tmp"
move /y "%~4\%~2.tmp" "%~4\%~2.done" >nul
exit /b 0
