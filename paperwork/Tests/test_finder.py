"""Tests for the search, without the network: python3 -I -B Tests/test_finder.py"""
import csv, importlib.util, json, sys, tempfile, unittest, urllib.error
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
    def load(self):
        sys.argv = ["finder.py", str(self.dir)]
        spec = importlib.util.spec_from_file_location("finder", HERE.parent / "Resources/jobs/finder.py"); self.f = importlib.util.module_from_spec(spec); spec.loader.exec_module(self.f)
        self.f.get = self.get; self.f.SEARCHES = []; self.f.time.sleep = lambda s: None
    def tearDown(self): self.tmp.cleanup()
    def get(self, url, ask=None):
        self.asked.append(url)
        for k, v in self.pages.items():
            if k in url:
                if callable(v): v = v(ask)
                if isinstance(v, Exception): raise v
                return v if isinstance(v, bytes) else json.dumps(v).encode()
        raise urllib.error.HTTPError(url, 404, "Not found", {}, None)
    def inbox(self): return json.loads((self.dir / "inbox.json").read_text())

    def test_ends_in_time(self):
        self.load(); self.f.START -= self.f.LONGEST + 1
        got = self.f.look([dict(company="Kiteday", board="ashby", token="kiteday")], set(), set())
        self.assertEqual([(g[1], g[2]) for g in got], [([], "no time left")]); self.assertEqual(self.asked, [])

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
        plain = self.f.text_of("<p>𝗘𝘅𝗽𝗲𝗿𝗶𝗲𝗻𝗰𝗲: 𝟰+ 𝘆𝗿𝘀, 𝗜𝗡𝗥 𝟮𝟬-𝟴𝟬 𝗟𝗣𝗔 ₹½ café</p>"); self.assertEqual(plain, "Experience: 4+ yrs, INR 20-80 LPA ₹½ café", "fancy letters become plain, and the rest stays"); self.assertEqual(self.f.min_years(plain), 4)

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

    # ---------- career sites of big companies ----------

    def one(self, board, token, **more):
        self.f.load_companies = lambda: [dict(company="Tide", board=board, token=token, ai_first="", all_remote="", **more)]
        return self.f.run()
    def workday(self, jobs, total=None, facets=None):
        """Answers like a Workday site. Keeps what was asked in self.questions."""
        self.questions = []
        def answer(ask):
            self.questions.append(ask)
            here = bool(ask["appliedFacets"])
            return dict(total=(len(jobs) if total is None else total) if here else 900, jobPostings=jobs if here else [], facets=facets or [dict(facetParameter="jobFamily", values=[dict(descriptor="Engineering", id="e")]), dict(facetParameter="where", values=[dict(facetParameter="cities", values=[dict(descriptor="Pune, India", id="p")]), dict(facetParameter="country", values=[dict(descriptor="Norway", id="n"), dict(descriptor="India", id="i")])])])
        self.pages["/jobs"] = answer

    def test_workday(self):
        row = lambda t, where, path, ago: dict(title=t, locationsText=where, externalPath=f"/job/{path}", postedOn=ago)
        self.pages["/job/x/AI-Engineer_J1"] = dict(jobPostingInfo=dict(title="AI Engineer", jobDescription="<p>4+ years of experience</p>", location="Pune, India", additionalLocations=["Bengaluru, India"], startDate=ago(4)[:10], canApply=True))
        self.workday([row("AI Engineer", "2 Locations", "Oslo/AI-Engineer_J1", "Posted 3 Days Ago"), row("Cook", "Pune, India", "Pune/Cook_J2", "Posted Today"), row("ML Engineer", "Pune, India", "Pune/ML-Engineer_J3", "Posted 30+ Days Ago")])
        r = self.one("workday", "tide.wd5/Jobs"); self.assertEqual((r["new"], r["problems"]), (1, []), "the one whose page doesn't answer waits")
        j = self.inbox()[0]; self.assertEqual([j[k] for k in ("id", "company", "place", "posted", "min_years", "url")], ["workday:tide.wd5/Jobs:AI-Engineer_J1", "Tide", "India, outside Bengaluru", ago(4)[:10], 4, "https://tide.wd5.myworkdayjobs.com/Jobs/job/Oslo/AI-Engineer_J1"])
        self.assertEqual([q["appliedFacets"] for q in self.questions], [{}, dict(country=["i"])], "the country rather than a city"); self.assertEqual(self.questions[1]["searchText"], "", "everything, when there is little")
        self.load(); self.workday([], total=300); r = self.one("workday", "tide.wd5/Jobs")
        self.assertEqual([(q["appliedFacets"], q["searchText"]) for q in self.questions], [(dict(country=["i"]), "")] + [(dict(country=["i"]), w) for w in self.f.WORDS], "it remembers how the site calls India")
        self.assertEqual(len(self.inbox()), 1, "not in the answer doesn't mean closed")
        self.pages["/job/x/AI-Engineer_J1"] = urllib.error.HTTPError("", 404, "", {}, None); self.one("workday", "tide.wd5/Jobs"); self.assertEqual(self.inbox(), [], "but a page that is gone does")

    def test_workday_without_india(self):
        self.workday([], facets=[dict(facetParameter="country", values=[dict(descriptor="Norway", id="n"), dict(descriptor="Indiana", id="x")])]); self.assertEqual(list(self.f.workday("tide.wd5/Jobs")), []); self.assertEqual(len(self.questions), 1)
        self.assertEqual(self.f.in_india([dict(facetParameter="cities", values=[dict(descriptor="Pune", id="p"), dict(descriptor="Oslo", id="o"), dict(descriptor="IN-Hyderabad", id="h")])]), dict(cities=["p", "h"]))

    def test_too_fast(self):
        asked, no = [], lambda ask: (asked.append(1), urllib.error.HTTPError("", 429, "", {}, None))[1]
        self.pages["/api/pcsx/search"] = lambda ask: no(ask) if not asked else dict(data=dict(count=0, positions=[]))
        self.assertEqual(self.one("eightfold", "tide.com/tide.com")["problems"], []); self.assertGreater(self.f.NEXT["tide.com"] - self.f.time.monotonic(), 0, "not too fast"); self.assertEqual((len(asked), self.f.REFUSED), (1, {"tide.com": 1}), "it waits after the first no")
        self.f.REFUSED.clear(); asked.clear(); self.pages["/api/pcsx/search"] = no; self.assertEqual(self.one("eightfold", "tide.com/tide.com")["problems"], [], "it gets its turn later"); self.assertEqual(len(asked), 2, "and stops after the second")
        self.assertEqual(self.f.fetch(dict(board="eightfold", token="sub.tide.com/tide.com"), light=True)[2], "HTTP 429"); self.assertEqual(len(asked), 2, "for every company there")
        self.f.note(dict(board="eightfold", token="tide.com/tide.com"))["since"] = ago(3); self.assertEqual(self.one("eightfold", "tide.com/tide.com")["problems"], ["Tide (eightfold): HTTP 429"], "but not for days")

    def test_turns(self):
        self.load(); l = [dict(company=n, board="workday", token=n.lower(), ai_first="", all_remote="") for n in "ABCD"]; asked = []
        for n, days in [("A", 1), ("C", 3), ("D", 2)]: self.f.note(dict(board="workday", token=n.lower()))["since"] = ago(days)
        self.f.fetch = lambda c, light: (asked.append(c["company"]), (c, [], None))[1]
        list(self.f.look_all(l, set(), set())); self.assertEqual("".join(asked), "BCDA", "who waited longest goes first"); self.assertGreater(self.f.note(l[1])["since"], ago(1))

    def test_eightfold(self):
        p = dict(id=7100001, name="ML Engineer", standardizedLocations=["Hyderabad, TS, IN"], postedTs=int(NOW.timestamp()) - 86400, workLocationOption="onsite"); self.pages["position_details"] = dict(data=dict(p, jobDescription="<p>Boats</p>")); self.pages["/api/pcsx/search"] = dict(data=dict(count=1, positions=[p]))
        self.one("eightfold", "jobs.tide.com/tide.com"); j = self.inbox()[0]; self.assertEqual([j[k] for k in ("id", "place", "text", "url")], ["eightfold:jobs.tide.com/tide.com:7100001", "India, outside Bengaluru", "Boats", "https://jobs.tide.com/careers/job/7100001"])
        self.assertEqual(self.f.read("https://jobs.tide.com/careers/job/7100001?hl=en")["title"], "ML Engineer"); self.assertIsNone(self.f.board_of("https://other.com/careers/job/7112345"), "only for a company that is searched")

    def test_oracle(self):
        self.pages["RequisitionDetails"] = dict(items=[dict(Id="9", Title="AI Engineer", PrimaryLocation="PUNE, India", ExternalPostedStartDate=ago(2), ExternalDescriptionStr="<p>Boats</p>", ExternalResponsibilitiesStr="<p>Boats</p>", ExternalQualificationsStr="<p>Arms</p>")])
        self.pages["recruitingCEJobRequisitions"] = dict(items=[dict(requisitionList=[dict(Id="9", Title="AI Engineer", PrimaryLocation="PUNE, India", PostedDate=ago(2)[:10])])])
        self.one("oracle", "tide.oraclecloud.com/CX_1"); j = self.inbox()[0]; self.assertEqual((j["id"], j["text"]), ("oracle:tide.oraclecloud.com/CX_1:9", "Boats\nArms"), "nothing twice")

    def test_own_sites(self):
        self.pages["amazon.jobs"] = dict(jobs=[dict(id_icims="5", title="Applied Scientist, AI", job_path="/en/jobs/5/x", posted_date=NOW.strftime("%B %d, %Y"), description="Boats<br/>Sails", basic_qualifications="- 3+ years of experience", locations=[json.dumps(dict(normalizedCityName="Pune", normalizedCountryCode="IND", type="ONSITE"))])])
        self.one("amazon", "amazon"); j = self.inbox()[0]; self.assertEqual((j["id"], j["place"], j["text"], j["min_years"]), ("amazon:amazon:5", "India, outside Bengaluru", "Boats\nSails\n# Basic qualifications\n- 3+ years of experience", 3)); self.assertEqual(self.f.read("https://www.amazon.jobs/en/jobs/5/x")["title"], "Applied Scientist, AI")
        g = ["6", "AI Engineer", None, [None, "<ul><li>Sail</li></ul>"], [None, "<p>Arms</p>"], None, None, "Google", None, [["Pune, Maharashtra, India"]], [None, "<p>Boats</p>"], [2], [int(NOW.timestamp()), 0]]
        page = lambda key, data: f"AF_initDataCallback({{key: '{key}', hash: '2', data:{json.dumps(data)}, sideChannel: {{}}}});".encode(); self.pages["jobs/results?"] = page("ds:1", [[g], None, 1, 20]); self.pages["jobs/results/6"] = page("ds:0", [g]); self.pages["jobs/results/7"] = page("ds:0", [])
        self.one("google", "google"); self.assertEqual(next(j["text"] for j in self.inbox() if j["id"] == "google:google:6"), "Boats\n# Responsibilities\n• Sail\nArms")
        self.assertEqual([self.f.more(dict(id=f"google:google:{n}")) for n in (6, 7, 8)], [True, False, False], "a page without a job is a closed one")
        a = dict(postingTitle="ML Engineer", locations=[dict(city="Pune", countryName="India")], postDateInGMT=ago(1)); wrap = lambda d: f"x.__staticRouterHydrationData = JSON.parse({json.dumps(json.dumps(dict(loaderData=d)))});".encode()
        self.pages["apple.com/en-in/search"] = wrap(dict(search=dict(searchResults=[dict(a, id="20-1"), dict(a, id="PIPE-3")]))); self.pages["apple.com/en-in/details/20-1"] = wrap(dict(jobDetails=dict(jobsData=dict(a, jobSummary="Boats", minimumQualifications="Arms"))))
        self.one("apple", "apple"); self.assertEqual([(j["id"], j["text"]) for j in self.inbox() if j["id"].startswith("apple")], [("apple:apple:20-1", "Boats\n# Minimum qualifications\nArms")])
        self.pages["all-jobs"] = b'{"applyUrl":"u","category":"Engineering","id":"31","locations":["Remote - India - Remote"],"portalId":"2","title":"Senior \\"AI\\" Engineer","type":null}'; self.pages["careers/details/31"] = b"<h1>Senior AI Engineer</h1><p>Engineering</p><p>Apply for this job</p><h2>Role</h2><p>Boats</p><footer>x</footer>"
        self.one("atlassian", "atlassian"); j = next(j for j in self.inbox() if j["id"] == "atlassian:atlassian:31"); self.assertEqual((j["place"], j["text"]), ("Remote, India", "# Role\nBoats"))
        d = dict(props=dict(pageProps=dict(regularJobs=[dict(office=[dict(name="Hyderabad")], data=dict(id=n, displayName=t, jobUrl=f"x-{n}", jobDescription=dict(websiteDescription="Boats", peopleWeAreLookingForHtml="<p>Arms</p>"))) for n, t in ((1, "Lead, Tech (GAITech)"), (2, "Lead, Tech (Trading)"), (3, "Lead - Human Capital (GAI)"))]))); self.pages["deshawindia"] = f'<script id="__NEXT_DATA__" type="x">{json.dumps(d)}</script>'.encode()
        self.one("deshaw", "deshaw"); self.assertEqual([(j["title"], j["text"]) for j in self.inbox() if j["id"].startswith("deshaw")], [("Lead, Tech (GAI Tech)", "Boats\n# Who we're looking for\nArms")])

    def test_sitemap(self):
        self.pages["sitemap.xml"] = b"<urlset><url><loc>https://jobs.tide.com/en/job/pune/senior-ai-engineer/27/81</loc></url><url><loc>https://jobs.tide.com/job/oslo/ai-engineer/27/82</loc></url><url><loc>https://jobs.tide.com/location/india-jobs/27/2</loc></url></urlset>"
        self.pages["27/81"] = b'<script type="application/ld+json">' + json.dumps({"@type": "JobPosting", "title": "Senior AI Engineer &amp; Sailor", "datePosted": ago(1)[:10], "description": "<p>Boats</p>", "jobLocation": [dict(address=dict(addressLocality="Pune", addressCountry="IN"))]}).encode() + b"</script>"
        r = self.one("sitemap", "jobs.tide.com"); self.assertEqual((r["jobs"], [(j["title"], j["place"], j["text"]) for j in self.inbox()]), (2, [("Senior AI Engineer & Sailor", "India, outside Bengaluru", "Boats")]))
        self.pages["sitemap.xml"] = b"<urlset></urlset>"; self.one("sitemap", "jobs.tide.com"); self.assertEqual(self.inbox(), [], "this list is complete, so it has closed")

    def test_rippling(self):
        row = dict(uuid=U, name="AI Engineer", url=f"https://ats.rippling.com/tide/jobs/{U}"); self.pages[f"board/tide/jobs/{U}"] = dict(name="AI Engineer", workLocations=["Pune, India", "Oslo"], createdOn=ago(3), description=dict(company="<p>Tide</p>", role="<p>Boats</p>")); self.pages["board/tide/jobs"] = [dict(row, workLocation=dict(label=l)) for l in ("Pune, India", "Oslo")]
        self.one("rippling", "tide"); self.assertEqual([(j["place"], j["text"], j["posted"]) for j in self.inbox()], [("India, outside Bengaluru", "Boats\nTide", ago(3)[:10])], "one job in two cities"); self.assertEqual(self.f.read(row["url"])["company"], "Tide")

    def test_links_to_big_sites(self):
        self.f.load_companies = lambda: [dict(company=n, board=b, token=t) for n, b, t in (("Google", "google", "google"), ("Apple", "apple", "apple"), ("Tide", "sitemap", "jobs.tide.com"), ("Brook", "oracle", "brook.fa.us2.oraclecloud.com/CX_1"))]
        for link, want in [("https://tide.wd5.myworkdayjobs.com/en-US/Jobs/job/Pune/AI-Engineer_J1/apply", ("workday", "tide.wd5/Jobs", "AI-Engineer_J1")), ("https://tide.wd5.myworkdayjobs.com/Jobs/job/AI-Engineer_J1-2?a=b", ("workday", "tide.wd5/Jobs", "AI-Engineer_J1-2")), ("https://www.google.com/about/careers/applications/jobs/results/88935756050899654-ai", ("google", "google", "88935756050899654")), ("https://jobs.apple.com/en-in/details/200699236-1052/ai", ("apple", "apple", "200699236-1052")),
                           ("https://jobs.tide.com/job/pune/ai/27/81", ("sitemap", "jobs.tide.com", "81")), ("https://brook.fa.us2.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1/job/9", ("oracle", "brook.fa.us2.oraclecloud.com/CX_1", "9")), ("https://jobs.other.com/job/pune/ai/27/81", None)]: self.assertEqual(self.f.board_of(link), want, link)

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
        names = {c["company"] for c in l}; tiers = list(csv.DictReader((HERE.parent / "Resources/jobs/tiers.csv").read_text().splitlines())); self.assertGreater(len(tiers), 200); self.assertEqual({t["tier"] for t in tiers}, {"1", "2"}); self.assertEqual(len({t["company"] for t in tiers}), len(tiers), "no company twice")
        self.assertEqual([t["company"] for t in tiers if (t["company"] in names) == bool(t["look"])], [], "each is searched, or has a page to look at yourself")

if __name__ == "__main__": unittest.main()
