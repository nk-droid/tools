"""Tests for the search, without the network: python3 -I -B Tests/test_finder.py"""
import importlib.util, json, sys, tempfile, unittest, urllib.error
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
NOW = datetime.now(timezone.utc)
def ago(days): return (NOW - timedelta(days=days)).isoformat()
U = "0f0e0d0c-1111-2222-3333-444455556666"

def job(n, title="AI Engineer", place="Remote - India", days=1, text="<p>3+ years of experience with Python</p>"):
    return dict(id=n, title=title, location=dict(name=place), offices=[], absolute_url=f"https://job-boards.greenhouse.io/acme/jobs/{n}", first_published=ago(days), content=text)

class Finder(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); self.dir = Path(self.tmp.name); self.pages = {}; self.asked = []
        (self.dir / "rules.json").write_text(json.dumps(dict(avoid=["Old Employer"], watch=["greenhouse:acme:99", "greenhouse:acme:1"])))
        self.load()
        self.f.load_companies = lambda: [dict(company="Acme", board="greenhouse", token="acme", ai_first="", all_remote="")]
        self.f.SEARCHES = []; self.f.time.sleep = lambda s: None
    def load(self):
        sys.argv = ["finder.py", str(self.dir)]
        spec = importlib.util.spec_from_file_location("finder", HERE.parent / "Resources/jobs/finder.py"); self.f = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.f)
        self.f.get = self.get
    def tearDown(self): self.tmp.cleanup()
    def get(self, url):
        self.asked.append(url)
        for k, v in self.pages.items():
            if k in url:
                if isinstance(v, Exception): raise v
                return v if isinstance(v, bytes) else json.dumps(v).encode()
        raise urllib.error.HTTPError(url, 404, "Not found", {}, None)
    def inbox(self): return json.loads((self.dir / "inbox.json").read_text())

    def test_titles(self):
        for t in ["AI Engineer", "Senior Machine Learning Engineer", "Forward Deployed Engineer", "LLM Developer"]: self.assertTrue(self.f.title_ok(t), t)
        for t in ["AI Engineering Manager", "ML Intern", "Sales Engineer, AI", "Backend Engineer", "AI Trainer"]: self.assertFalse(self.f.title_ok(t), t)
        self.assertTrue(self.f.title_ok("Backend Engineer", ai_first=True))

    def test_places(self):
        def at(l, title="AI Engineer", all_remote=False): r = self.f.place(dict(location=l, offices="", title=title), all_remote); return r and r[0]
        self.assertEqual([at("Remote, India"), at("Pune, India"), at("Bengaluru, India"), at("Remote (Worldwide)"), at("Remote, US"), at("London"), at("Remote", "AI Engineer - India")], [3, 2, 0, 2, None, None, 3])
        self.assertEqual(at("Bengaluru", all_remote=True), 3)

    def test_years(self):
        for t, n in [("3+ years of experience", 3), ("Experience: 2-4 years in Python", 2), ("We are 10 years old", None), ("5+ years building services", 5), ("", None)]: self.assertEqual(self.f.min_years(t), n, t)

    def test_text(self):
        self.assertEqual(self.f.text_of("<p><strong>What you&#39;ll do</strong></p><ul><li>Build <b>it</b></li><li><p>Run</p></li></ul><p>A&amp;B</p>"), "# What you'll do\n• Build it\n• Run\nA&B")

    def test_run(self):
        self.pages["boards/acme/jobs"] = dict(jobs=[job(1), job(2, "AI Engineer", "Pune, India", 3), job(3, place="Berlin"), job(4, "Office Manager"), job(5, "ML Engineer", days=90), job(6, "ML Engineer", "Bengaluru, India", 2)])
        r = self.f.run()
        self.assertEqual((r["boards"], r["jobs"], r["new"], r["problems"]), (1, 6, 2, []))
        self.assertEqual([j["id"] for j in self.inbox()], ["greenhouse:acme:1", "greenhouse:acme:6"], "the same job in two cities is one, and Bengaluru is last")
        self.assertEqual(self.inbox()[0]["min_years"], 3)
        self.assertEqual(r["closed"], ["greenhouse:acme:99"], "one that is being applied to has closed")
        self.assertEqual((self.dir / "inbox.json").stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.f.run()["new"], 0, "nothing is new twice")
        self.pages["boards/acme/jobs"] = dict(jobs=[job(6, "ML Engineer", "Bengaluru, India", 2, "<p>New text</p>")]); self.f.run()
        self.assertEqual([(j["id"], j["text"]) for j in self.inbox()], [("greenhouse:acme:6", "New text")], "closed ones leave, and changed ones are updated")

    def test_run_when_a_board_fails(self):
        self.pages["boards/acme/jobs"] = dict(jobs=[job(1)]); self.f.run()
        self.pages["boards/acme/jobs"] = urllib.error.HTTPError("", 500, "", {}, None); r = self.f.run()
        self.assertEqual(r["problems"], ["Acme (greenhouse): HTTP 500"]); self.assertEqual(r["closed"], [], "no answer doesn't mean closed"); self.assertEqual(len(self.inbox()), 1, "and nothing is lost")

    def test_avoided(self):
        self.f.load_companies = lambda: [dict(company="Old Employer Inc.", board="greenhouse", token="acme", ai_first="", all_remote="")]
        self.pages["boards/acme/jobs"] = dict(jobs=[job(1)]); self.assertEqual(self.f.run()["new"], 0)

    def test_links(self):
        for link, want in [("https://job-boards.greenhouse.io/acme/jobs/123", ("greenhouse", "acme", "123")), ("https://boards.greenhouse.io/embed/job_app?for=acme&token=123", ("greenhouse", "acme", "123")), (f"https://jobs.lever.co/acme/{U}/apply", ("lever", "acme", U)), (f"https://jobs.ashbyhq.com/Acme%20Co/{U}", ("ashby", "Acme Co", U)), ("https://apply.workable.com/acme/j/A1B2/", ("workable", "acme", "A1B2")), ("https://apply.workable.com/j/A1B2", ("workable", "", "A1B2")), ("https://www.linkedin.com/jobs/view/1", None)]:
            self.assertEqual(self.f.board_of(link), want, link)

    def test_read(self):
        self.pages["boards/acme/jobs"] = dict(jobs=[job(1), job(2, place="Berlin")])
        self.assertEqual(self.f.read("https://job-boards.greenhouse.io/acme/jobs/2")["place"], "Berlin", "also a place the search leaves out")
        self.assertEqual(self.f.read("https://job-boards.greenhouse.io/acme/jobs/1")["company"], "Acme"); self.assertIsNone(self.f.read("https://job-boards.greenhouse.io/acme/jobs/7")); self.assertIsNone(self.f.read("https://example.com"))
        self.f.final = lambda u: "https://apply.workable.com/tide/j/A1/"; self.pages["accounts/tide/jobs/A1"] = dict(title="ML Engineer", location=dict(city="Pune", country="India"), published=ago(2), description="<p>Boats</p>", requirements="<ul><li>Arms</li></ul>")
        j = self.f.read("https://apply.workable.com/j/A1"); self.assertEqual((j["company"], j["place"], j["text"]), ("Tide", "India, outside Bengaluru", "Boats\n# Requirements\n• Arms"))

    def test_questions(self):
        self.pages["jobs/1?questions=true"] = dict(questions=[dict(label="First Name", required=True, fields=[dict(type="input_text")]), dict(label="Used <b>Kafka</b>? *", required=False, fields=[dict(type="multi_value_single_select", values=[dict(label="Yes"), dict(label="No")])])])
        self.assertEqual(self.f.questions("https://job-boards.greenhouse.io/acme/jobs/1"), [dict(label="First Name", kind="text", options=[], required=True), dict(label="Used Kafka?", kind="choice", options=["Yes", "No"], required=False)])
        self.pages["jobs/A1/form"] = [dict(fields=[dict(label="Boats?", type="boolean", required=True), dict(label="Which?", type="dropdown", options=[dict(value="Big")])])]
        self.assertEqual([(q["label"], q["options"]) for q in self.f.questions("https://apply.workable.com/acme/j/A1/")], [("Boats?", ["Yes", "No"]), ("Which?", ["Big"])])
        card = json.dumps(dict(fields=[dict(text="Why us?", type="textarea", required=True)])).replace('"', "&quot;"); self.pages[f"{U}/apply"] = f'<input type="hidden" value="{card}" name="cards[1][baseTemplate]">'.encode()
        self.assertEqual(self.f.questions(f"https://jobs.lever.co/acme/{U}"), [dict(label="Why us?", kind="long", options=[], required=True)]); self.assertEqual(self.f.questions("https://example.com"), [])

    def test_probe(self):
        self.pages["lever.co/v0/postings/tide"] = [dict(id=U, text="AI Engineer", categories=dict(location="Pune, India"), hostedUrl="u", createdAt=int(NOW.timestamp() * 1000))]
        r = self.f.probe(["tide", "acme"]); self.assertEqual((r["added"], r["known"], r["found"][0]["board"]), (1, ["acme"], "lever"))
        self.assertIn("tide,lever,tide", (self.dir / "companies.csv").read_text())

    def test_companies(self):
        self.load(); l = self.f.load_companies(); self.assertGreater(len(l), 150)
        self.assertEqual({c["board"] for c in l} - set(self.f.BOARDS), set()); self.assertEqual(len({(c["board"], c["token"]) for c in l}), len(l), "no board twice")

if __name__ == "__main__": unittest.main()
