#!/usr/bin/python3
"""Tests of the helper. Everything happens in a temporary folder that stands in for the home folder."""
import base64
import io
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "../helper"))
import pinpoint_helper as h

HELPER = os.path.join(HERE, "../helper/pinpoint_helper.py")


def webp(size=40):
    body = b"WEBPVP8 " + struct.pack("<I", size) + b"\0" * size
    return b"RIFF" + struct.pack("<I", len(body)) + body


def picture(name="1.webp", raw=None):
    return {"name": name, "data": base64.b64encode(raw or webp()).decode()}


def framed(message):
    body = message if isinstance(message, bytes) else json.dumps(message).encode()
    return struct.pack("=I", len(body)) + body


class Case(unittest.TestCase):
    def setUp(self):
        self.box = tempfile.TemporaryDirectory()
        self.home = os.path.realpath(self.box.name)
        self.old = (h.BASE, os.environ["HOME"])
        h.BASE, os.environ["HOME"] = self.home + "/out", self.home
        self.servers = []

    def tearDown(self):
        for s in self.servers:
            s.kill()
            s.wait()
            s.stdout.close()
        h.BASE, os.environ["HOME"] = self.old
        self.box.cleanup()

    def folder(self, path, git=False):
        full = os.path.join(self.home, path)
        os.makedirs(full + "/.git" if git else full, exist_ok=True)
        return full

    def refuses(self, words, f, *args):
        with self.assertRaises(h.Problem) as e:
            f(*args)
        self.assertIn(words, str(e.exception))


class Messages(Case):
    def test_there_and_back(self):
        out = io.BytesIO()
        h.write_message(out, {"a": "é"})
        out.seek(0)
        self.assertEqual(h.read_message(out), {"a": "é"})

    def test_nothing_and_broken(self):
        self.assertIsNone(h.read_message(io.BytesIO(b"")))
        self.assertIsNone(h.read_message(io.BytesIO(b"\1\0")))
        self.refuses("cut off", h.read_message, io.BytesIO(struct.pack("=I", 50) + b"{}"))
        for bad in (b"{", b"\xff\xfe", b"[]", b"7", b"[" * 200000):
            self.refuses("couldn't be read", h.read_message, io.BytesIO(framed(bad)))

    def test_too_big_is_refused_before_it_is_read(self):
        class Head(io.BytesIO):
            def read(self, n=-1):
                assert n <= 4, "it tried to read it all"
                return super().read(n)
        self.refuses("too much", h.read_message, Head(struct.pack("=I", 0xFFFFFFFF)))

    def test_unknown_requests(self):
        for m in ({}, {"op": "run"}, {"op": ["save"]}, {"op": "__class__"}):
            self.refuses("don't fit", h.answer, m)
        self.assertEqual(h.answer({"op": "hello"}), {"ok": True, "lineup": False})

    def start(self, data, *args):
        done = subprocess.run([HELPER, *args], input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env={"HOME": self.home, "PYTHONPATH": "/nowhere"})
        return done.returncode, done.stdout, done.stderr

    def test_as_chrome_starts_it(self):
        code, out, _ = self.start(framed({"op": "hello"}), h.ORIGIN)
        self.assertEqual((code, h.read_message(io.BytesIO(out))), (0, {"ok": True, "lineup": False}))
        code, out, _ = self.start(framed(b"nonsense"), h.ORIGIN)
        self.assertFalse(h.read_message(io.BytesIO(out))["ok"])

    def test_only_this_extension(self):
        for who in ([], ["chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/"], ["x", h.ORIGIN]):
            code, out, _ = self.start(framed({"op": "hello"}), *who)
            self.assertEqual((code, out), (1, b""))

    def test_the_id_fits_the_extension(self):
        import hashlib
        with open(os.path.join(HERE, "../extension/manifest.json")) as f:
            key = base64.b64decode(json.load(f)["key"])
        name = "".join(chr(97 + int(c, 16)) for c in hashlib.sha256(key).hexdigest()[:32])
        self.assertEqual(h.ORIGIN, "chrome-extension://%s/" % name)


class Saving(Case):
    def save(self, **more):
        return h.save(dict({"text": "see @@x/1.webp", "mark": "@@x", "pictures": [picture()]}, **more))["folder"]

    def test_pictures_and_text(self):
        folder = self.save(pictures=[picture(), picture("12.webp")])
        self.assertTrue(h.SET_NAME.fullmatch(os.path.basename(folder)))
        self.assertEqual(sorted(os.listdir(folder)), ["1.webp", "12.webp", "notes.txt"])
        with open(folder + "/notes.txt") as f:
            self.assertEqual(f.read(), "see %s/1.webp" % folder)
        with open(folder + "/1.webp", "rb") as f:
            self.assertEqual(f.read(), webp())
        self.assertEqual([os.stat(p).st_mode & 0o777 for p in (h.BASE, folder, folder + "/1.webp", folder + "/notes.txt")], [0o700, 0o700, 0o600, 0o600])

    def test_two_in_the_same_second(self):
        self.assertEqual(len({self.save() for _ in range(3)}), 3)

    def test_names_that_lead_elsewhere(self):
        for name in ("../1.webp", "/etc/1.webp", "1.webp/..", ".webp", "1.png", "notes.txt", "1.webp\n", "a.webp", "", None, 7):
            with self.assertRaises(h.Problem, msg=repr(name)):
                self.save(pictures=[{"name": name, "data": picture()["data"]}])
        self.refuses("name", lambda: self.save(pictures=[picture(), picture()]))
        self.assertFalse(os.path.exists(h.BASE))

    def test_only_pictures(self):
        for raw in (b"#!/bin/sh\n" + b"x" * 60, webp() + b"more", webp()[:-4], b"RIFF" + b"\0" * 60, webp().replace(b"VP8 ", b"JUNK")):
            self.refuses("damaged", lambda: self.save(pictures=[picture(raw=raw)]))
        self.refuses("damaged", lambda: self.save(pictures=[{"name": "1.webp", "data": "@@@@"}]))
        self.refuses("too big", lambda: self.save(pictures=[{"name": "1.webp", "data": "A" * 9_000_000}]))
        self.refuses("too big", lambda: self.save(pictures=[{"name": "1.webp", "data": 5}]))

    def test_messages_with_wrong_parts(self):
        for more in ({"text": None}, {"text": ""}, {"mark": "x" * 99}, {"mark": 3}, {"pictures": None}, {"pictures": ["x"]}, {"pictures": [picture()] * 501}, {"text": "a\0b"}, {"text": "x" * 2_000_001}):
            self.refuses("missing", lambda: self.save(**more))

    def test_a_planted_link(self):
        self.folder("elsewhere")
        os.symlink(self.home + "/elsewhere", h.BASE)
        self.refuses("not a normal folder", self.save)
        self.assertEqual(os.listdir(self.home + "/elsewhere"), [])
        os.unlink(h.BASE)
        open(h.BASE, "w").close()
        self.refuses("not a normal folder", self.save)

    def test_a_folder_of_someone_else(self):
        self.folder("out")
        real = os.getuid
        os.getuid = lambda: real() + 1
        try:
            self.refuses("someone else", self.save)
        finally:
            os.getuid = real

    def test_an_open_folder_is_closed(self):
        os.chmod(self.folder("out"), 0o777)
        self.save()
        self.assertEqual(os.stat(h.BASE).st_mode & 0o777, 0o700)

    def make_set(self, name, days, *files):
        d = self.folder("out/" + name)
        for f in files:
            open(os.path.join(d, f), "w").close()
        at = time.time() - days * 86400
        os.utime(d, (at, at))

    def test_old_sets_go_and_nothing_else(self):
        self.make_set("2026-01-01_10-00-00", 8, "notes.txt", "1.webp")
        self.make_set("2026-01-01_10-00-00-2", 8, "notes.txt")
        self.make_set("2026-01-02_10-00-00", 6, "notes.txt")
        self.make_set("2026-01-03_10-00-00", 30, "notes.txt", "mine.doc")
        self.make_set("2026-01-04_10-00-00", 30)
        self.make_set("holiday", 30, "notes.txt")
        target = self.folder("precious")
        open(target + "/notes.txt", "w").close()
        os.utime(target, (1, 1))
        os.symlink(target, h.BASE + "/2026-01-05_10-00-00")
        new = os.path.basename(self.save())
        self.assertEqual(sorted(os.listdir(h.BASE)), sorted(["2026-01-02_10-00-00", "2026-01-03_10-00-00", "2026-01-04_10-00-00", "2026-01-05_10-00-00", "holiday", new]))
        self.assertEqual(os.listdir(target), ["notes.txt"])


class Projects(Case):
    def serve(self, folder, address="127.0.0.1", port=0):
        code = "import socket, time; s = socket.socket(socket.AF_INET6 if ':' in %r else socket.AF_INET); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1); s.bind((%r, %d)); s.listen(); print(s.getsockname()[1], flush=True); time.sleep(60)" % (address, address, port)
        p = subprocess.Popen([sys.executable, "-c", code], cwd=folder, stdout=subprocess.PIPE)
        self.servers.append(p)
        return int(p.stdout.readline())

    def test_a_server_in_a_project(self):
        self.folder("code/shop", git=True)
        port = self.serve(self.folder("code/shop/apps/web"))
        for host in ("localhost", "127.0.0.1", "app.localhost"):
            self.assertEqual(h.project({"url": "http://%s:%d/a?b" % (host, port)}), {"folder": self.home + "/code/shop", "inside": "apps/web"})

    def test_without_git_it_is_the_folder(self):
        port = self.serve(self.folder("code/plain"))
        self.assertEqual(h.project({"url": "http://localhost:%d/" % port}), {"folder": self.home + "/code/plain", "inside": ""})

    def test_never_a_guess(self):
        nothing = {"folder": None}
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            free = s.getsockname()[1]
        for url in ("http://localhost:%d/" % free, "https://shop.example/", "http://192.168.1.4:3000/", "http://localhost:99999/", "http://localhost:abc/", "ftp://localhost/", "http://[", "about:blank"):
            self.assertEqual(h.project({"url": url}), nothing, url)
        for folder in ("", ".cache/tool", "Library/Application Support/x", "Documents"):
            self.assertEqual(h.project({"url": "http://localhost:%d/" % self.serve(self.folder(folder))}), nothing, folder)

    def test_a_port_shared_by_two_projects(self):
        port = self.serve(self.folder("code/one", git=True))
        self.serve(self.folder("code/two", git=True), "::1", port)
        self.assertEqual(h.project({"url": "http://localhost:%d/" % port}), {"folder": None})

    def test_programs_that_only_pass_on(self):
        for name in ("com.docker.backend", "ssh", "limactl", "nginx", "OrbStack Helper", "Code Helper (Plugin)"):
            self.assertTrue(h.PASS_ON.search(name), name)
        for name in ("node", "python3.12", "ruby", "bun", "next-server", "php"):
            self.assertFalse(h.PASS_ON.search(name), name)

    def test_file_pages(self):
        repo, loose = self.folder("code/shop", git=True), self.folder("mocks")
        self.folder("code/shop/design")
        for p in (repo + "/design/a b.html", loose + "/x.html", self.folder("Downloads") + "/y.html"):
            open(p, "w").close()
        self.assertEqual(h.project({"url": "file://%s/design/a%%20b.html" % repo})["folder"], repo)
        self.assertEqual(h.project({"url": "file://%s/x.html#top" % loose})["folder"], loose)
        for bad in ("file://%s/Downloads/y.html" % self.home, "file://%s/none.html" % loose, "file:///etc/hosts", "file://server/share/a.html", "file:///%00"):
            self.assertEqual(h.project({"url": bad}), {"folder": None}, bad)

    def test_a_worktree_and_a_home_with_git(self):
        self.folder("", git=True)
        tree = self.folder("code/tree/src")
        open(self.home + "/code/tree/.git", "w").close()
        self.assertEqual(h.project_root(tree), self.home + "/code/tree")
        self.assertEqual(h.project_root(self.folder("code/other")), self.home + "/code/other")
        self.assertIsNone(h.project_root(self.home))


class Lineup(Case):
    def install(self, script="echo '{\"id\":\"1\",\"state\":\"waiting\"}'", mode=0o755):
        program = self.home + "/Line up"
        with open(program, "w") as f:
            f.write("#!/bin/sh\nfor a in \"$@\"; do printf '%%s\\n' \"$a\"; done > '%s/args'\nenv > '%s/env'\n%s\n" % (self.home, self.home, script))
        os.chmod(program, mode)
        self.point(program)

    def point(self, text):
        with open(self.folder("Library/Application Support/Lineup") + "/command-path", "w") as f:
            f.write(text + "\n")

    def add(self, **more):
        self.project = self.folder("code/shop", git=True)
        self.set = h.save({"text": "x", "mark": "@@", "pictures": [picture()]})["folder"]
        return h.lineup(dict({"set": self.set, "project": self.project, "title": "Bigger", "with": "claude"}, **more))

    def test_only_when_it_is_really_there(self):
        self.assertIsNone(h.lineup_program())
        for text in ("", "Lineup", "/nowhere/Lineup", self.home, "/bin/echo\n/bin/sh"):
            self.point(text)
            self.assertIsNone(h.lineup_program(), text)
        self.install(mode=0o644)
        self.assertIsNone(h.lineup_program())
        self.install(mode=0o777)
        self.assertIsNone(h.lineup_program())
        self.install()
        self.assertEqual(h.lineup_program(), self.home + "/Line up")
        self.refuses("Choose Claude or Codex", lambda: self.add(**{"with": "sh"}))

    def test_the_contract(self):
        self.install()
        os.environ["CLAUDE_TEST"] = "1"
        try:
            self.assertEqual(self.add(title="--in \"$(touch x)\"; `id`\nnow"), {"state": "waiting"})
        finally:
            del os.environ["CLAUDE_TEST"]
        with open(self.home + "/args") as f:
            self.assertEqual(f.read().splitlines(), ["add", "--in", self.project, "--with", "claude", "--title", "in \"$(touch x)\"; `id` now", "--file", self.set + "/notes.txt", "--attach", self.set])
        with open(self.home + "/env") as f:
            self.assertNotIn("CLAUDE", f.read())

    def test_every_answer(self):
        self.install("echo '{\"id\":\"1\",\"state\":\"needs-folder\"}'")
        self.assertEqual(self.add(), {"state": "needs-folder"})
        self.install("echo \"Can't read that\" >&2; exit 1")
        self.refuses("Can't read that", self.add)
        self.install("exit 1")
        self.refuses("stopped with an error", self.add)
        for odd in ("echo hello", "echo '[]'", "echo '{\"state\":\"gone\"}'", "true"):
            self.install(odd)
            self.refuses("couldn't be read", self.add)

    def test_folders_that_are_not_ours(self):
        self.install()
        for more in ({"set": self.home}, {"set": h.BASE + "/../out/2026-01-01_10-00-00"}, {"set": h.BASE + "/2026-01-01_10-00-00"}):
            self.refuses("pictures are gone", lambda: self.add(**more))
        for more in ({"project": "/"}, {"project": self.home}, {"project": self.home + "/nowhere"}, {"project": "code/shop"}):
            self.refuses("project folder", lambda: self.add(**more))


if __name__ == "__main__":
    unittest.main(verbosity=1)
