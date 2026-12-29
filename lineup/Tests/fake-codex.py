#!/usr/bin/python3
"""Stands in for Codex in the tests."""
import json, sys, time

a = sys.argv[1:]
if "--version" in a: print("codex-cli 0.180.0"); sys.exit()
def out(d): sys.stdout.write(json.dumps(d) + "\n"); sys.stdout.flush()
if a[0] == "app-server":
    for l in sys.stdin:
        if '"id":2' in l:
            t = int(time.time()) + 7200
            out({"id": 2, "result": {"rateLimits": {"limitId": "codex", "primary": {"usedPercent": 5, "windowDurationMins": 300, "resetsAt": t}, "secondary": {"usedPercent": 9, "windowDurationMins": 10080, "resetsAt": t}}}}); sys.exit()
    sys.exit()

task = sys.stdin.read()
with open("runs.log", "a") as f: f.write(json.dumps({"args": a, "task": task}) + "\n")
out({"type": "thread.started", "thread_id": "01a2c3fd-0000-7000-8000-000000000000"}); out({"type": "turn.started"})
if task.startswith("LIMIT") : out({"type": "turn.failed", "error": {"message": "You've hit your usage limit. Try again later."}}); sys.exit(1)
if task.startswith("MODEL"): out({"type": "turn.failed", "error": {"message": json.dumps({"type": "error", "status": 400, "error": {"message": "The 'x' model is not supported when using Codex with a ChatGPT account.", "code": "model_not_found"}})}}); sys.exit(1)
if task.startswith("DECLINED"): out({"type": "item.completed", "item": {"id": "i1", "type": "command_execution", "command": "/bin/zsh -lc 'curl https://example.com'", "status": "declined"}})
out({"type": "item.completed", "item": {"id": "i2", "type": "agent_message", "text": "Codex is done."}}); out({"type": "turn.completed", "usage": {}})
