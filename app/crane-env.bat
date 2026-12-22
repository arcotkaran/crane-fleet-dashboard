@echo off
rem Shared settings and start-up checks, called by the other batch files.
rem The Controller password is typed in when the dashboard starts and is passed in the
rem CRANE_PW environment variable. It is never written to a file.
if not defined PLINK set "PLINK=C:\Program Files\PuTTY\plink.exe"
set "SSH_USER=craneops"

if not exist "%PLINK%" echo plink not found at %PLINK%& exit /b 1
if not defined CRANE_PW echo No Controller password. Start the dashboard with start-dashboard.bat and type it in.& exit /b 1

rem Some PCs make plink stop at "Access granted. Press Return to begin session."
rem -no-antispoof skips that prompt. Only passed when this plink supports it.
set "NOSPOOF="
"%PLINK%" <nul 2>&1 | find "-no-antispoof" >nul
if not errorlevel 1 set "NOSPOOF=-no-antispoof"

set AUTH=-pw "%CRANE_PW%"
exit /b 0
