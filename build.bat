@echo off
setlocal EnableExtensions
REM =====================================================================
REM build.bat  --  RUN THIS MANUALLY (double-click or your own cmd.exe).
REM DO NOT let the AI agent launch this file. It MUST run OUTSIDE the
REM agent sandbox so cjpm build can use the full machine RAM.
REM (If the agent starts it, the build still hits the sandbox memory
REM  cap and crashes -- exactly what this script is meant to avoid.)
REM =====================================================================

set "RUNTIME_DIR=D:\UCT\projects\uctoo\apps\agentskills-runtime"
set "CANGJIE_BIN=D:\Program Files (x86)\Cangjie\tools\bin"
set "LOG=%RUNTIME_DIR%\build.log"
set "STATUS=%RUNTIME_DIR%\build_status.txt"
set "ERR=%RUNTIME_DIR%\build_errors.txt"

REM Prefer explicit full path to cjpm; fall back to PATH lookup.
if exist "%CANGJIE_BIN%\cjpm.exe" (set "CJPM=%CANGJIE_BIN%\cjpm.exe") else (set "CJPM=cjpm")

cd /d "%RUNTIME_DIR%" || (echo CD_FAIL & exit /b 2)

echo [%date% %time%] BUILD_START > "%STATUS%"
echo [%date% %time%] LOG=%LOG% >> "%STATUS%"

REM IMPORTANT: capture output with  > log 2>&1 .
REM Never pipe to judge success (e.g.  2>&1 | tail ) -- a pipe hides
REM the real exit code and makes the build loop think it passed.
"%CJPM%" build > "%LOG%" 2>&1
set "RC=%ERRORLEVEL%"

echo [%date% %time%] BUILD_END exit=%RC% >> "%STATUS%"
if "%RC%"=="0" (
  echo STATUS=OK >> "%STATUS%"
) else (
  echo STATUS=FAIL >> "%STATUS%"
  findstr /i /c:"error" "%LOG%" | findstr /v /i /c:"0 error" > "%ERR%" 2>nul
)
echo DONE >> "%STATUS%"
echo Build finished with exit=%RC%. See %STATUS% and %LOG%.
endlocal
