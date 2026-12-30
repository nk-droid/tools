#!/usr/bin/python3 -I
"""Pinpoint's helper. Chrome starts it for one message from the extension, and it answers with one.

It saves pictures and text into /tmp/pinpoint, finds the project behind a page on this Mac, and adds tasks to Lineup.
"""
import base64
import binascii
import json
import os
import re
import stat
import struct
import subprocess
import sys
import time
from urllib.parse import unquote, urlsplit

ORIGIN = "chrome-extension://kkkonjagpccdamffidhpjlpimbfmepap/"
BASE = "/tmp/pinpoint"
KEEP_DAYS = 7
MOST_IN = 60_000_000
MOST_PICTURE = 6_000_000
SET_NAME = re.compile(r"\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d(-\d{1,2})?")
PICTURE_NAME = re.compile(r"\d{1,4}\.webp")
# Programs that only pass a page on, so their folder says nothing about it.
PASS_ON = re.compile(r"docker|vpnkit|orbstack|colima|lima|qemu|ssh|nginx|caddy|httpd|haproxy|traefik|ngrok|cloudflared|adb|Code Helper", re.I)


class Problem(Exception):
    """Something the owner can read."""


# ---- Messages from Chrome: four bytes with the length, then JSON

def read_message(stream):
    head = stream.read(4)
    if len(head) < 4:
        return None
    size = struct.unpack("=I", head)[0]
    if size > MOST_IN:
        raise Problem("That is too much for one go. Copy fewer notes at a time")
    body = stream.read(size)
    if len(body) < size:
        raise Problem("The message was cut off")
    try:
        message = json.loads(body.decode("utf-8"))
    except (ValueError, RecursionError):
        raise Problem("The message couldn't be read")
    if not isinstance(message, dict):
        raise Problem("The message couldn't be read")
    return message


def write_message(stream, message):
    body = json.dumps(message).encode("utf-8")
    stream.write(struct.pack("=I", len(body)) + body)
    stream.flush()


def text(message, name, most):
    value = message.get(name)
    if not isinstance(value, str) or not value or len(value) > most or "\0" in value:
        raise Problem("The message is missing something (%s)" % name)
    return value


# ---- The folder for pictures and text

def open_base():
    """Opens /tmp/pinpoint without following a link. Others can write to /tmp, so it has to be ours."""
    try:
        os.mkdir(BASE, 0o700)
    except FileExistsError:
        pass
    try:
        fd = os.open(BASE, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except OSError:
        raise Problem("%s is not a normal folder. Remove it and try again" % BASE)
    if os.fstat(fd).st_uid != os.getuid():
        os.close(fd)
        raise Problem("%s belongs to someone else, so nothing was saved" % BASE)
    os.fchmod(fd, 0o700)
    return fd


def write_file(name, data, folder):
    fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=folder)
    with os.fdopen(fd, "wb") as f:
        f.write(data)


def clean_old(base, now=None):
    """Removes sets older than a week. Only what Pinpoint made: the names have to fit, and nothing else may be inside."""
    now = now or time.time()
    for name in os.listdir(base):
        if not SET_NAME.fullmatch(name):
            continue
        try:
            fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=base)
        except OSError:
            continue
        try:
            info, inside = os.fstat(fd), os.listdir(fd)
            ours = info.st_uid == os.getuid() and "notes.txt" in inside and all(n == "notes.txt" or PICTURE_NAME.fullmatch(n) for n in inside)
            if not ours or now - info.st_mtime < KEEP_DAYS * 86400:
                continue
            for n in inside:
                os.unlink(n, dir_fd=fd)
            os.rmdir(name, dir_fd=base)
        except OSError:
            pass
        finally:
            os.close(fd)


def picture_bytes(data):
    """Only a whole WebP picture gets through."""
    if not isinstance(data, str) or len(data) > MOST_PICTURE * 4 // 3 + 4:
        raise Problem("A picture is too big")
    try:
        raw = base64.b64decode(data, validate=True)
    except (binascii.Error, ValueError):
        raise Problem("A picture is damaged")
    whole = len(raw) > 30 and raw[:4] == b"RIFF" and raw[8:12] == b"WEBP" and raw[12:16] in (b"VP8 ", b"VP8L", b"VP8X")
    if not whole or struct.unpack("<I", raw[4:8])[0] != len(raw) - 8:
        raise Problem("A picture is damaged")
    return raw


def save(message):
    words, mark, pictures = text(message, "text", 2_000_000), text(message, "mark", 60), message.get("pictures")
    if not isinstance(pictures, list) or len(pictures) > 500 or not all(isinstance(p, dict) for p in pictures):
        raise Problem("The message is missing something (pictures)")
    files = {}
    for p in pictures:
        name = p.get("name")
        if not isinstance(name, str) or not PICTURE_NAME.fullmatch(name) or name in files:
            raise Problem("A picture has a name that isn't allowed")
        files[name] = picture_bytes(p.get("data"))
    base = open_base()
    try:
        clean_old(base)
        stamp = time.strftime("%Y-%m-%d_%H-%M-%S")
        for name in [stamp] + ["%s-%d" % (stamp, i) for i in range(2, 100)]:
            try:
                os.mkdir(name, 0o700, dir_fd=base)
                break
            except FileExistsError:
                continue
        else:
            raise Problem("Too many sets at once. Try again in a second")
        folder = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=base)
        try:
            path = "%s/%s" % (BASE, name)
            for n, raw in files.items():
                write_file(n, raw, folder)
            write_file("notes.txt", words.replace(mark, path).encode("utf-8", "replace"), folder)
        finally:
            os.close(folder)
    except OSError as e:
        raise Problem("The pictures couldn't be saved: %s" % (e.strerror or e))
    finally:
        os.close(base)
    return {"folder": path}


# ---- Which project a page comes from

def project_root(folder):
    """The git root of a folder, or the folder itself. None if that says nothing, like the home folder."""
    home, folder = os.path.realpath(os.path.expanduser("~")), os.path.realpath(folder)
    if not os.path.isdir(folder):
        return None
    if folder.startswith(home + "/"):
        first = os.path.relpath(folder, home).split("/")[0]
        if first.startswith(".") or first == "Library":
            return None
    elif not folder.startswith(("/private/tmp/", "/private/var/folders/", "/Volumes/")):
        return None
    wide = {home} | {os.path.join(home, n) for n in ("Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures", "Public")}
    at = folder
    while at not in wide and at != "/":
        if os.path.exists(os.path.join(at, ".git")):
            return at
        at = os.path.dirname(at)
    return None if folder in wide else folder


def run(*args):
    try:
        return subprocess.run(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=5).stdout.decode("utf-8", "replace")
    except (OSError, subprocess.TimeoutExpired):
        return ""


def server_folders(port):
    """The working folder of every program that listens on a port. None for one that can't be known."""
    pids = {l[1:] for l in run("/usr/sbin/lsof", "-nP", "-iTCP:%d" % port, "-sTCP:LISTEN", "-Fp").splitlines() if l[:1] == "p" and l[1:].isdigit()}
    folders = set()
    for pid in pids:
        program = run("/bin/ps", "-ww", "-o", "comm=", "-p", pid).strip()
        cwd = [l[1:] for l in run("/usr/sbin/lsof", "-a", "-p", pid, "-d", "cwd", "-Fn").splitlines() if l[:1] == "n"]
        folders.add(cwd[0] if program and not PASS_ON.search(os.path.basename(program)) and len(cwd) == 1 else None)
    return folders


def project(message):
    try:
        url = urlsplit(text(message, "url", 2000))
        host, port = url.hostname or "", url.port
    except ValueError:
        return {"folder": None}
    if url.scheme == "file" and host in ("", "localhost"):
        page = unquote(url.path)
        folders = {os.path.dirname(os.path.realpath(page))} if "\0" not in page and os.path.isfile(page) else set()
    elif url.scheme in ("http", "https") and (host in ("localhost", "127.0.0.1", "::1") or host.endswith(".localhost")):
        folders = server_folders(port or (443 if url.scheme == "https" else 80))
    else:
        folders = set()
    roots = {project_root(f) if f else None for f in folders}
    # Two programs from different projects can share a port. Then it isn't clear which one answered.
    if len(roots) != 1 or None in roots:
        return {"folder": None}
    root = roots.pop()
    inside = os.path.relpath(os.path.realpath(folders.pop()), root) if url.scheme != "file" and len(folders) == 1 else "."
    return {"folder": root, "inside": "" if inside == "." else inside}


# ---- Lineup

def lineup_program():
    """The path that Lineup wrote down, if a program is really there."""
    try:
        with open(os.path.expanduser("~/Library/Application Support/Lineup/command-path"), encoding="utf-8") as f:
            path = f.read(4096).strip()
        info = os.stat(path) if path.startswith("/") and "\n" not in path else None
    except (OSError, ValueError):
        return None
    safe = info and stat.S_ISREG(info.st_mode) and info.st_uid in (0, os.getuid()) and not info.st_mode & 0o002
    return path if safe and os.access(path, os.X_OK) else None


def lineup(message):
    program, name = lineup_program(), text(message, "set", 200)
    folder, title, who = text(message, "project", 1000), text(message, "title", 300), message.get("with")
    if who not in ("claude", "codex"):
        raise Problem("Choose Claude or Codex")
    if not program:
        raise Problem("Lineup isn't on this Mac any more")
    if os.path.dirname(name) != BASE or not SET_NAME.fullmatch(os.path.basename(name)) or os.path.islink(name) or not os.path.isfile(name + "/notes.txt"):
        raise Problem("The pictures are gone. Try again")
    if project_root(folder) != folder:
        raise Problem("The project folder isn't there any more")
    title = re.sub(r"[\x00-\x1f\x7f]+", " ", title).strip().lstrip("-") or "Screen notes"
    env = {k: v for k, v in os.environ.items() if k in ("HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "PATH")}
    try:
        done = subprocess.run([program, "add", "--in", folder, "--with", who, "--title", title, "--file", name + "/notes.txt", "--attach", name],
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30, env=env)
    except subprocess.TimeoutExpired:
        raise Problem("Lineup took too long to answer")
    except OSError:
        raise Problem("Lineup couldn't be started")
    if done.returncode:
        said = done.stderr.decode("utf-8", "replace").strip().splitlines()
        raise Problem(said[0][:300] if said else "Lineup stopped with an error")
    try:
        answer = json.loads(done.stdout.decode("utf-8", "replace"))
        state = answer["state"]
    except (ValueError, KeyError, TypeError):
        state = None
    if state not in ("waiting", "needs-folder"):
        raise Problem("Lineup's answer couldn't be read. Look in Lineup before you add it again")
    return {"state": state}


DOES = {"hello": lambda m: {"lineup": bool(lineup_program())}, "project": project, "save": save, "lineup": lineup}


def answer(message):
    does = DOES.get(message.get("op")) if isinstance(message.get("op"), str) else None
    if not does:
        raise Problem("The extension and the helper don't fit together. Reload Pinpoint in Chrome")
    return dict(does(message), ok=True)


def main():
    if ORIGIN not in sys.argv[1:2]:
        sys.exit("Only the Pinpoint extension can use this.")
    os.umask(0o077)
    try:
        message = read_message(sys.stdin.buffer)
        if message is None:
            return
        reply = answer(message)
    except Problem as e:
        reply = {"ok": False, "error": str(e)}
    except Exception as e:
        reply = {"ok": False, "error": "The helper ran into a problem (%s)" % type(e).__name__}
    write_message(sys.stdout.buffer, reply)


if __name__ == "__main__":
    main()
