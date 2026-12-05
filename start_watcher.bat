@echo off
REM =====================================================================
REM start_watcher.bat -- launches build_watcher.py OUTSIDE the agent sandbox.
REM The watcher runs cjpm build with the full machine RAM, which the
REM sandbox memory cap cannot provide.
REM
REM Manual use: double-click this file (or run it from your own cmd).
REM
REM NOTE for agent-side launch: the "start "" /MIN" + "pause" combo below
REM gets its child process tree reaped when the calling tool call ends.
REM For an agent-driven launch, spawn the python process as a long-lived
REM background task instead (Bash/PowerShell with run_in_background),
REM and make sure build_trigger.txt contains "idle" beforehand -- a
REM leftover "stop" makes the watcher exit immediately on startup.
REM =====================================================================
set "RUNTIME_DIR=D:\UCT\projects\uctoo\apps\agentskills-runtime"
set "PYTHON=C:\Users\patrick\.workbuddy\binaries\python\versions\3.13.12\python.exe"
if not exist "%PYTHON%" set "PYTHON=python"
start "" /MIN "%PYTHON%" "%RUNTIME_DIR%\build_watcher.py"
echo Watcher launched (minimized). It polls build_trigger.txt.
echo   write "go"      -> build (cjpm build, sandbox-safe on your machine)
echo   write "go-run"  -> start runtime + health-check (https://127.0.0.1:443/hello)
echo   write "stop-run"-> stop the running server
echo   write "stop"    -> stop server and exit watcher
echo Read build_status.txt / run_status.txt for results.
pause
