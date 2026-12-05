#!/usr/bin/env python3
# build_watcher.py -- runs on the USER's machine, OUTSIDE the agent sandbox.
#
# What it does:
#   Polls build_trigger.txt and acts on it. Two kinds of work:
#
#   (A) BUILD (heavy, uses full machine RAM -- the part the agent sandbox
#       cannot do):
#       agent writes "go"  -> watcher sees "go" -> writes "building"
#                            -> runs build.bat (cjpm build)
#                            -> on finish writes "idle"
#       agent polls build_status.txt for "DONE", then runs analysis.
#
#   (B) RUN / HEALTH-CHECK (also must run on the user machine, because the
#       agent sandbox cannot bind ports / run the long-lived server):
#       agent writes "go-run"   -> watcher launches `cjpm run ...` (HTTPS
#                                   server, reads PORT from .env => 443 in
#                                   local dev) in the background, then polls
#                                   https://javatoarktsapi.uctoo.com/hello until
#                                   healthy or timeout, writes result to run_status.txt
#       agent writes "stop-run" -> watcher terminates the running server
#       agent polls run_status.txt for RUN_HEALTHY / RUN_FAILED / RUN_STOPPED
#
#   (Z) SHUTDOWN:
#       agent writes "stop" -> watcher stops any running server, then exits.
#
# This file is pure stdlib and must run on the user's real Python (any 3.x).

import os
import time
import ssl
import subprocess
import urllib.request

RUNTIME_DIR = r"D:\UCT\projects\uctoo\apps\agentskills-runtime"
TRIGGER = os.path.join(RUNTIME_DIR, "build_trigger.txt")
STATUS = os.path.join(RUNTIME_DIR, "build_status.txt")
RUN_STATUS = os.path.join(RUNTIME_DIR, "run_status.txt")
RUN_LOG = os.path.join(RUNTIME_DIR, "run.log")
WATCHER_LOG = os.path.join(RUNTIME_DIR, "watcher.log")
BUILD_BAT = os.path.join(RUNTIME_DIR, "build.bat")
BUILD_RELEASE_BAT = os.path.join(RUNTIME_DIR, "build-release.bat")
POLL_INTERVAL = 60.0

# Local dev runtime listens on .env PORT (443) over HTTPS, served under the
# production-consistent domain (hosts file maps it to 127.0.0.1).
HEALTH_URL = "https://javatoarktsapi.uctoo.com/hello"
HEALTH_CHECK_ROUNDS = 40      # *5s = up to 200s for the server to come up
HEALTH_CHECK_SLEEP = 5

# Long-lived server subprocess handle (set while running).
current_run_proc = None


def log(msg):
    line = "[%s] %s" % (time.strftime("%Y-%m-%d %H:%M:%S"), msg)
    print(line, flush=True)
    try:
        with open(WATCHER_LOG, "a", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception:
        pass


def read_trigger():
    try:
        with open(TRIGGER, "r", encoding="utf-8") as f:
            return f.read().strip().lower()
    except FileNotFoundError:
        return ""


def write_trigger(text):
    try:
        with open(TRIGGER, "w", encoding="utf-8") as f:
            f.write(text)
    except Exception as e:
        log("WARN cannot write trigger: %s" % e)


def write_run_status(state, extra=""):
    line = "[%s] %s %s" % (time.strftime("%Y/%m/%d %H:%M:%S"), state, extra)
    try:
        with open(RUN_STATUS, "w", encoding="utf-8") as f:
            f.write(line + "\n")
    except Exception as e:
        log("WARN cannot write run_status: %s" % e)


def resolve_cjpm():
    cand = r"D:\Program Files (x86)\Cangjie\tools\bin\cjpm.exe"
    if os.path.exists(cand):
        return cand
    return "cjpm"


def run_build(bat=BUILD_BAT):
    label = "build-release.bat" if bat == BUILD_RELEASE_BAT else "build.bat"
    log("BUILD triggered -> running %s" % label)
    try:
        # Synchronous on purpose: the .bat writes build.log + build_status.txt.
        subprocess.run(["cmd", "/c", bat], cwd=RUNTIME_DIR, check=False)
    except Exception as e:
        log("ERROR running %s: %s" % (label, e))
    log("BUILD finished; resetting trigger to idle")
    write_trigger("idle")


def health_check(url, timeout=5):
    """Return HTTP status code if reachable, else None."""
    ctx = ssl._create_unverified_context()
    try:
        req = urllib.request.Request(url)
        with urllib.request.urlopen(req, context=ctx, timeout=timeout) as resp:
            return resp.status
    except Exception:
        return None


def run_runtime():
    """Launch the runtime server and health-check it."""
    global current_run_proc
    if current_run_proc is not None and current_run_proc.poll() is None:
        log("RUN: server already running, re-checking health only")
        _health_loop()
        return

    cjpm = resolve_cjpm()
    log("RUN triggered -> launching `cjpm run --skip-build --name magic.app`")
    try:
        with open(RUN_LOG, "w", encoding="utf-8") as lf:
            proc = subprocess.Popen(
                ["cmd", "/c", cjpm, "run", "--skip-build", "--name", "magic.app"],
                cwd=RUNTIME_DIR,
                stdout=lf,
                stderr=subprocess.STDOUT,
            )
        current_run_proc = proc
    except Exception as e:
        log("ERROR launching runtime: %s" % e)
        write_run_status("RUN_FAILED", "launch_error: %s" % e)
        return

    write_run_status("RUN_START", "log=%s" % RUN_LOG)
    _health_loop()


def _health_loop():
    global current_run_proc
    healthy = False
    for _ in range(HEALTH_CHECK_ROUNDS):
        time.sleep(HEALTH_CHECK_SLEEP)
        # Bail early if the process died.
        if current_run_proc is not None and current_run_proc.poll() is not None:
            log("RUN: server process exited (code=%s); see run.log"
                % current_run_proc.returncode)
            write_run_status("RUN_FAILED",
                             "process_exited code=%s; see run.log" % current_run_proc.returncode)
            return
        code = health_check(HEALTH_URL)
        if code is not None:
            healthy = True
            break
    if healthy:
        log("RUN: healthy at %s" % HEALTH_URL)
        write_run_status("RUN_HEALTHY", "url=%s" % HEALTH_URL)
    else:
        log("RUN: health check timed out; see run.log")
        write_run_status("RUN_FAILED",
                         "health_check_timeout url=%s; see run.log" % HEALTH_URL)


def stop_runtime():
    global current_run_proc
    if current_run_proc is not None and current_run_proc.poll() is None:
        log("RUN: stopping server")
        current_run_proc.terminate()
        try:
            current_run_proc.wait(timeout=10)
        except Exception:
            current_run_proc.kill()
    current_run_proc = None
    write_run_status("RUN_STOPPED", "")
    log("RUN: server stopped")


def main():
    log("watcher started; watching %s" % TRIGGER)
    log("triggers: 'go'=build(dev -O0, fast)  'go-release'=build(release -O2)  'go-run'=run+health  'stop-run'=stop server  'stop'=exit")
    while True:
        try:
            cmd = read_trigger()
            if cmd == "go":
                write_trigger("building")
                run_build(BUILD_BAT)
                # run_build() already reset trigger to "idle"
            elif cmd == "go-release":
                write_trigger("building")
                run_build(BUILD_RELEASE_BAT)
                # run_build() already reset trigger to "idle"
            elif cmd == "go-run":
                write_trigger("idle")
                run_runtime()
            elif cmd == "stop-run":
                write_trigger("idle")
                stop_runtime()
            elif cmd == "stop":
                log("stop signal received; cleaning up and exiting")
                stop_runtime()  # stop server if still running
                break
            else:
                # idle / building / empty / unknown -> nothing to do
                pass
        except Exception as e:
            log("loop error: %s" % e)
        time.sleep(POLL_INTERVAL)


if __name__ == "__main__":
    main()
