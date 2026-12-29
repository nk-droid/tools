#!/usr/bin/python3
"""Stands in for Claude Code in the tests. The first word of the task says how to behave.
It notes each run in runs.log in the folder it works in."""
import json, os, signal, subprocess, sys, time

a = sys.argv[1:]
if "--version" in a: print("2.1.358 (Claude Code)"); sys.exit()
def value(n): return a[a.index(n) + 1] if n in a else None
def out(d): sys.stdout.write(json.dumps(d) + "\n"); sys.stdout.flush()

if "--input-format" in a:                                  # asked for limits
    sys.stdin.readline()
    t = time.strftime("%Y-%m-%dT%H:%M:%S+00:00", time.gmtime(time.time() + 7200))
    out({"type": "control_response", "response": {"subtype": "success", "response": {"rate_limits": {
        "five_hour": {"utilization": 12, "resets_at": t}, "seven_day": {"utilization": 30, "resets_at": t}}}}})
    sys.exit()

task = sys.stdin.read()
session = value("--resume") or value("--session-id")
resumed = "--resume" in a
with open("runs.log", "a") as f: f.write(json.dumps({"args": a, "task": task, "path": os.environ.get("PATH"), "env": [k for k in os.environ if k.startswith(("CLAUDE", "ANTHROPIC", "LINEUP"))]}) + "\n")
first = "first" if not os.path.exists("word") else open("word").read()
if not resumed: first = task.split()[0]; open("word", "w").write(first)

def init(): out({"type": "system", "subtype": "init", "session_id": session})
def says(t, **k): out({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "text", "text": t}]}, **k})
def uses(i, n, d): out({"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "tool_use", "id": i, "name": n, "input": d}]}})
def end(t, **k): out({"type": "result", "subtype": "success", "is_error": False, "result": t, "session_id": session, "permission_denials": [], **k})

if first == "OK":
    init(); uses("t1", "Bash", {"command": "ls", "description": "List the files"}); open("made.txt", "w").write("x"); end("**Done.** Made one file.\n\nMore about it.")
elif first == "REFUSE":
    command = "git push origin main"
    init()
    if resumed:                                            # ask the check that Lineup sets up, like Claude would
        hook = json.load(open(value("--settings")))["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
        def ask(c, cwd=os.getcwd()):
            q = json.dumps({"tool_name": "Bash", "tool_input": {"command": c, "description": "again"}, "cwd": cwd})
            return "allow" in subprocess.run(hook, shell=True, input=q, capture_output=True, text=True).stdout
        end("Pushed." if ask(command) and not ask(command + " --force") and not ask("git push") and not ask(command, "/tmp") else "The check was wrong")
    else:
        uses("t1", "Bash", {"command": command, "description": "Push it"})
        out({"type": "system", "subtype": "permission_denied", "tool_name": "Bash", "tool_use_id": "t1", "decision_reason_type": "asyncAgent"})
        end("I couldn't push.", permission_denials=[{"tool_name": "Bash", "tool_use_id": "t1", "tool_input": {"command": command, "description": "Push it"}}])
elif first == "LIMIT":
    init()
    if resumed: end("Finished after the wait.")
    else:
        out({"type": "rate_limit_event", "rate_limit_info": {"status": "rejected", "resetsAt": time.time() + 1, "unifiedWindows": {"five_hour": {"utilization": 1.0, "resetsAt": time.time() + 1}, "seven_day": {"utilization": 0.3, "resetsAt": time.time() + 9999}}}})
        says("You've hit your session limit", error="rate_limit")
        end("You've hit your session limit", is_error=True, api_error_status=429); sys.exit(1)
elif first in ("FLAKY", "DOWN"):
    init()
    n = len(open("runs.log").readlines())
    if first == "FLAKY" and n == 3: end("Third time lucky.")
    else: says("API Error: 529 Overloaded", error="overloaded"); end("API Error: 529 Overloaded", is_error=True, api_error_status=529); sys.exit(1)
elif first == "LOGIN":
    says("Not logged in. Please run /login", error="authentication_failed"); end("Not logged in. Please run /login", is_error=True); sys.exit(1)
elif first == "BROKEN":
    sys.stderr.write("error: unknown option\n"); sys.exit(1)
elif first == "GONE":
    if resumed: sys.stderr.write("No conversation found with session ID: x\n"); sys.exit(1)
    n = len(open("runs.log").readlines()); init()
    if n == 1: says("API Error: 500", error="server_error"); end("API Error: 500", is_error=True, api_error_status=500); sys.exit(1)
    end("Started over.")
elif first == "SLOW":                                      # works for a few seconds, then is done
    init(); uses("t1", "Bash", {"command": "make", "description": "Build it"}); time.sleep(float(task.split()[1])); end("Slow but done.")
elif first == "STUBBORN":                                  # starts others, one in a group of its own, and doesn't want to stop
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    c = [subprocess.Popen(["/bin/sleep", "300"]), subprocess.Popen(["/bin/sleep", "301"], start_new_session=True),
         subprocess.Popen(["/bin/sh", "-c", "trap '' TERM; /bin/sleep 302; /bin/sleep 303"], start_new_session=True)]
    open("children", "w").write(" ".join(str(p.pid) for p in c)); init(); uses("t1", "Bash", {"command": "make", "description": "Build it"}); time.sleep(300)
elif first == "LONG":
    init(); sys.stdout.write("this is not json\n{\"type\":\"assist\n\n\x00\xff\n")
    out({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "x", "content": "y" * 6_000_000}]}})
    sys.stdout.write("z" * 40_000_000 + "\n"); sys.stdout.flush()
    sys.stdout.write(json.dumps({"type": "result", "subtype": "success", "is_error": False, "result": "Got through."}))        # no line end
