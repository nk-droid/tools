#!/usr/bin/env python3
"""Finds AI engineering jobs in India, or remote ones open to it, on public job boards.

  finder.py FOLDER run                searches everywhere and writes the matches to FOLDER/inbox.json
  finder.py FOLDER probe NAME [...]   looks for a company's board, and adds it when it hires in India or remotely
  finder.py FOLDER read LINK          one posting, for boards that can be read
  finder.py FOLDER questions LINK     what its application form asks, for boards that say so

Sources: company boards on Greenhouse, Lever, Ashby, Workable and Y Combinator (companies.csv here and in FOLDER), Y Combinator's
India page, the Himalayas and Jobicy remote job feeds, We Work Remotely's feeds, Hasjob, the monthly "Who is hiring" thread on
Hacker News, and Adzuna (which needs a free key in FOLDER/keys.json). All of them allow programs to read.
It never signs in, never submits anything, and sends no personal details. FOLDER/rules.json holds what to leave out.
The text of a job is only ever data. The result is one line of JSON.
"""
import csv, html, io, json, os, re, sys, time, urllib.error, urllib.parse, urllib.request
import xml.etree.ElementTree as ET
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from email.utils import parsedate_to_datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
JOBS = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE
COMPANIES = HERE / "companies.csv"  # comes with the app
MINE = JOBS / "companies.csv"  # added later
SEEN = JOBS / "seen.json"
INBOX = JOBS / "inbox.json"
KEYS = JOBS / "keys.json"  # {"adzuna_app_id": "...", "adzuna_app_key": "..."}
try:
    RULES = json.loads((JOBS / "rules.json").read_text())
except (OSError, ValueError):
    RULES = {}
AVOID = [re.sub(r"[^a-z0-9]", "", a.lower()) for a in RULES.get("avoid") or [] if a.strip()]
# Newest posts come first, and older ones are dropped. Bengaluru comes last, so its limit is tighter.
MAX_AGE_DAYS = {"Bengaluru": 21, "elsewhere": 45}

# ---------- what counts as a match ----------

ROLE = re.compile(
    r"\b(ai|a\.i\.|genai|gen ai|generative|llms?|agentic|agents?|machine learning|ml|mlops|llmops|nlp|"
    r"applied scientist|forward deployed|conversational|deep learning)\b", re.I)
ENGINEER = re.compile(r"\b(engineer|engineering|developer|scientist|sde|swe|architect|member of technical staff|mts)\b", re.I)
NOT_ROLE = re.compile(
    r"\b(intern|internship|graduate|trainee|apprentice|manager|director|head of|vp|vice president|principal|"
    r"distinguished|fellow|sales|account|marketing|recruit\w*|support|success|customer engineer|solutions? engineer|"
    r"solutions? architect|pre-?sales|designer|writer|annotat\w*|tutor|legal|finance|hardware|asic|rtl|silicon|"
    r"embedded|firmware|quality assurance|qa|sdet|test engineer|android|ios|frontend|front-end|electrical|"
    r"mechanical|field engineer|civil|counsel|security|compliance|storage|payments)\b", re.I)

INDIA = re.compile(
    r"\b(india|bengaluru|bangalore|hyderabad|pune|mumbai|gurgaon|gurugram|noida|delhi|ncr|chennai|kolkata|"
    r"ahmedabad|kochi|cochin|jaipur|indore|coimbatore|trivandrum|thiruvananthapuram|chandigarh|patna)\b", re.I)
BANGALORE = re.compile(r"\b(bengaluru|bangalore)\b", re.I)
OTHER_CITY = re.compile(
    r"\b(hyderabad|pune|mumbai|gurgaon|gurugram|noida|delhi|ncr|chennai|kolkata|ahmedabad|kochi|cochin|jaipur|"
    r"indore|coimbatore|trivandrum|thiruvananthapuram|chandigarh)\b", re.I)
GLOBAL_REMOTE = re.compile(r"\b(worldwide|anywhere|global(ly)?|apac|asia)\b", re.I)
REMOTE = re.compile(r"\bremote\b", re.I)
YEARS = re.compile(r"(?<![\d.])(\d{1,2})\s*(?:\+|plus)?\s*(?:-|–|—|to)?\s*(\d{1,2})?\s*\+?\s*(?:years|yrs)", re.I)

# ---------- fetching ----------

def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (job board reader)", "Accept": "application/json, */*"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read()

def final(url):
    """Where a link ends up."""
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (job board reader)"}), timeout=20) as r:
        return r.geturl()

def get_json(url):
    return json.loads(get(url))

BOLD_LINE = re.compile(r"<(p|div)[^>]*>\s*((?:<[^>/]+>\s*)*)([^<]{2,80}?)\s*(?:<(?:/(?!p|div)[^>]+|br ?/?)>\s*)*</\1>", re.I)

def text_of(raw):
    """Plain text that keeps the post's shape: '# ' starts a heading and '• ' starts a list item."""
    raw = html.unescape(raw or "")
    raw = BOLD_LINE.sub(lambda m: f"\n# {m[3]}\n" if re.search(r"<(strong|b)\b", m[2], re.I) else m[0], raw)
    raw = re.sub(r"<h\d[^>]*>", "\n# ", raw, flags=re.I)
    raw = re.sub(r"<li[^>]*>", "\n• ", raw, flags=re.I)
    raw = re.sub(r"<(br|/p|/li|/h\d|/div)[^>]*>", "\n", raw, flags=re.I)
    inline = r"(?:</?(?:strong|b|em|i|u|a|span)\b[^>]*>)+"  # inside a sentence, so only add a space between two words
    raw = re.sub(inline, "", re.sub(r"(?<=\w)" + inline + r"(?=\w)", " ", raw, flags=re.I), flags=re.I)
    raw = re.sub(r"[ \t\xa0]+", " ", html.unescape(re.sub(r"<[^>]+>", " ", raw)))
    raw = re.sub(r"• *\n\s*(# )?", "• ", raw)
    return "\n".join(line.strip() for line in raw.split("\n") if line.strip(" •#"))

def greenhouse(token, light=False):
    data = get_json(f"https://boards-api.greenhouse.io/v1/boards/{token}/jobs" + ("" if light else "?content=true"))
    for j in data.get("jobs", []):
        offices = [o.get("name") or "" for o in j.get("offices") or []]
        yield dict(id=f"greenhouse:{token}:{j['id']}", title=j["title"], location=(j.get("location") or {}).get("name", ""),
                   offices="; ".join(offices), url=j["absolute_url"],
                   posted=j.get("first_published") or j.get("updated_at"), pay="", text=text_of(j.get("content")))

def lever(token, light=False):
    for j in get_json(f"https://api.lever.co/v0/postings/{token}?mode=json"):
        c = j.get("categories") or {}
        locs = c.get("allLocations") or [c.get("location") or ""]
        pay = j.get("salaryRange") or {}
        body = "\n".join([j.get("descriptionPlain") or ""] + [f"# {l.get('text')}\n{text_of(l.get('content'))}" for l in j.get("lists") or []] + [j.get("additionalPlain") or ""])
        posted = datetime.fromtimestamp(j["createdAt"] / 1000, timezone.utc).isoformat() if j.get("createdAt") else None
        yield dict(id=f"lever:{token}:{j['id']}", title=j["text"], location="; ".join(locs) + (" (remote)" if j.get("workplaceType") == "remote" else ""),
                   offices=j.get("country") or "", url=j["hostedUrl"], posted=posted,
                   pay=f"{pay.get('currency')} {pay.get('min')} to {pay.get('max')}" if pay.get("min") else "", text=body.strip())

def ashby(token, light=False):
    data = get_json(f"https://api.ashbyhq.com/posting-api/job-board/{token}?includeCompensation=true")
    for j in data.get("jobs", []):
        if j.get("isListed") is False:
            continue
        locs = [j.get("location") or ""] + [s.get("location") or "" for s in j.get("secondaryLocations") or []]
        comp = (j.get("compensation") or {}).get("compensationTierSummary") or ""
        yield dict(id=f"ashby:{token}:{j['id']}", title=j["title"], location="; ".join(locs) + (" (remote)" if j.get("isRemote") else ""),
                   offices="", url=j["jobUrl"], posted=j.get("publishedAt"), pay=comp,
                   text=text_of(j.get("descriptionHtml")) or j.get("descriptionPlain") or "")

def full_text(job_id):
    """Greenhouse lists jobs without descriptions, so fetch one when it matches."""
    _, token, number = job_id.split(":")
    try:
        return text_of(get_json(f"https://boards-api.greenhouse.io/v1/boards/{token}/jobs/{number}").get("content"))
    except Exception:
        return ""

def workable(token, light=False):
    for j in get_json(f"https://apply.workable.com/api/v1/widget/accounts/{token}?details=true").get("jobs", []):
        locs = [", ".join(filter(None, (l.get("city"), l.get("country")))) for l in j.get("locations") or []]
        yield dict(id=f"workable:{token}:{j['shortcode']}", title=j["title"], offices="", url=j["url"], posted=j.get("published_on"),
                   location="; ".join(locs or [j.get("country") or ""]) + (" (remote)" if j.get("telecommuting") else ""),
                   pay="", text=text_of(j.get("description")))

def himalayas(query, light=False):
    """Remote jobs open to India, newest first. Gig and AI-training work is hidden."""
    for page in range(1, HIMALAYAS_PAGES + 1):
        q = urllib.parse.urlencode({"q": query, "country": "IN", "sort": "recent", "employment_type": "Full Time", "ai_training": "hide", "page": page})
        try:
            jobs = get_json(f"https://himalayas.app/jobs/api/search?{q}").get("jobs", [])
        except urllib.error.HTTPError as e:
            if e.code == 429 and page > 1:  # rate limit: keep what we have, the next run continues
                return
            raise
        if not jobs:
            return
        for j in jobs:
            open_to = j.get("locationRestrictions") or []
            posted = datetime.fromtimestamp(int(j["pubDate"]), timezone.utc).isoformat()
            pay = f"{j.get('currency')} {j['minSalary']} to {j.get('maxSalary')} {j.get('salaryPeriod') or ''}".strip() if j.get("minSalary") else ""
            yield dict(id=f"himalayas:{j['guid'].split('/companies/')[-1]}", company=j["companyName"], title=j["title"], offices="",
                       location="Remote, " + ("India" if "India" in open_to else "worldwide" if not open_to else "other"),
                       url=j["applicationLink"], posted=posted, pay=pay, text=text_of(j.get("description")))
        if age_days(posted) > MAX_AGE_DAYS["elsewhere"]:
            return

def hackernews(_, light=False):
    """Top-level posts in the latest 'Who is hiring' thread that name India or worldwide remote."""
    threads = get_json("https://hn.algolia.com/api/v1/search_by_date?tags=story,author_whoishiring&hitsPerPage=6")["hits"]
    thread = next(t for t in threads if "who is hiring" in t["title"].lower())
    for c in get_json(f"https://hn.algolia.com/api/v1/items/{thread['objectID']}").get("children", []):
        text = text_of(re.sub(r"<p>", "\n", c.get("text") or ""))
        head = text.split("\n")[0]
        if "|" not in head or not ROLE.search(text) or not ENGINEER.search(head):
            continue
        where = "Remote, India" if INDIA.search(head) and REMOTE.search(head) else head if INDIA.search(head) else \
                "Remote, worldwide" if REMOTE.search(head) and GLOBAL_REMOTE.search(head) else ""
        yield dict(id=f"hackernews:{c['id']}", company=head.split("|")[0].strip()[:60], title=head[:160], any_title=True, offices="",
                   location=where, url=f"https://news.ycombinator.com/item?id={c['id']}", posted=c.get("created_at"), pay="", text=text)

def jobicy(area, light=False):
    for j in get_json(f"https://jobicy.com/api/v2/remote-jobs?count=50&geo={area}").get("jobs", []):
        pay = f"{j.get('salaryCurrency')} {j['salaryMin']} to {j.get('salaryMax')} {j.get('salaryPeriod') or ''}".strip() if j.get("salaryMin") else ""
        yield dict(id=f"jobicy:{j['id']}", company=html.unescape(j["companyName"]), title=html.unescape(j["jobTitle"]), offices="",
                   location="Remote, " + j.get("jobGeo", ""), url=j["url"], posted=j.get("pubDate"), pay=pay,
                   text=text_of(j.get("jobDescription")))

HIRES_ANYWHERE = re.compile(r"(work|hire|hiring|live|based|located)[^.\n]{0,40}\b(anywhere in the world|from anywhere|worldwide|globally)\b", re.I)

def weworkremotely(category, light=False):
    for item in ET.fromstring(get(f"https://weworkremotely.com/categories/{category}.rss")).iter("item"):
        company, _, title = (item.findtext("title") or "").partition(":")
        region, countries, text = item.findtext("region") or "", item.findtext("country") or "", text_of(item.findtext("description"))
        # The site says "Anywhere in the World" even for US-only jobs, so look for proof in the countries or the post.
        where = "India" if INDIA.search(countries) or (not countries and INDIA.search(text)) else \
                "worldwide" if not countries and "anywhere" in region.lower() and HIRES_ANYWHERE.search(text) else countries or region
        yield dict(id=f"weworkremotely:{(item.findtext('guid') or item.findtext('link')).rsplit('/', 1)[-1]}", company=company.strip(),
                   title=title.strip(), offices="", location="Remote, " + (where if where in ("India", "worldwide") else "other"),
                   url=item.findtext("link"), posted=parsedate_to_datetime(item.findtext("pubDate")).isoformat(), pay="",
                   text=text)

def adzuna(query, light=False):
    """India-wide search. Descriptions are short extracts, so open the post before judging fit."""
    if not KEYS.exists():
        return
    keys = json.loads(KEYS.read_text())
    q = urllib.parse.urlencode({"app_id": keys["adzuna_app_id"], "app_key": keys["adzuna_app_key"], "title_only": query,
                                "results_per_page": 50, "max_days_old": MAX_AGE_DAYS["elsewhere"], "sort_by": "date"})
    for j in get_json(f"https://api.adzuna.com/v1/api/jobs/in/search/1?{q}").get("results", []):
        stated = j.get("salary_min") and str(j.get("salary_is_predicted")) != "1"
        yield dict(id=f"adzuna:{j['id']}", company=(j.get("company") or {}).get("display_name") or "Unknown", title=text_of(j["title"]),
                   offices="", location=", ".join((j.get("location") or {}).get("area") or ["India"]), url=j["redirect_url"],
                   posted=j.get("created"), pay=f"INR {j['salary_min']:.0f} to {j.get('salary_max') or 0:.0f} a year" if stated else "",
                   text=text_of(j.get("description")))

def yc_page(path):
    page = get(f"https://www.ycombinator.com/{path}").decode()
    return json.loads(html.unescape(re.search(r'data-page="([^"]+)"', page)[1]))["props"]

def ycombinator(token, light=False):
    """One startup's jobs, or 'india' for the page of startups hiring in India. Dates are only given as 'about 1 month'."""
    days = dict(hour=0, day=1, week=7, month=30, year=365)
    for j in yc_page("jobs/location/india" if token == "india" else f"companies/{token}/jobs").get("jobPostings") or []:
        here = token == "india" or re.search(r"\bIN\b", j["location"]) or INDIA.search(j["location"] + " " + j["title"])
        if j["role"] != "eng" or not here:
            continue
        age = re.search(r"(\d+) (hour|day|week|month|year)", j.get("createdAt") or "")
        posted = (datetime.now(timezone.utc) - timedelta(days=int(age[1]) * days[age[2]])).date().isoformat() if age else None
        text = ""
        if title_ok(j["title"], True) and (age_days(posted) or 0) <= MAX_AGE_DAYS["elsewhere"]:
            text = markdown_text(yc_page(j["url"].lstrip("/"))["job"].get("description") or "")
        where = "Remote, India" if REMOTE.search(j["location"]) else j["location"] + ", India"
        yield dict(id="ycombinator:" + j["url"].split("/")[2] + ":" + str(j["id"]), company=j["companyName"], title=j["title"], location=where, offices="",
                   url="https://www.ycombinator.com" + j["url"], posted=posted, pay=j.get("salaryRange") or "", text=text, any_title=title_ok(j["title"], True))

def markdown_text(text):
    text = re.sub(r"^\s*[*-] +", "• ", text, flags=re.M)
    text = re.sub(r"^\s*(?:#+ *|\*\*)([^*\n]{2,80}?):?(?:\*\*)?:?\s*$", r"# \1", text, flags=re.M)
    return "\n".join(line.strip() for line in text.replace("**", "").split("\n") if line.strip())

def hasjob(_, light=False):
    """The latest 20 or so posts on an Indian startup job board."""
    atom = "{http://www.w3.org/2005/Atom}"
    for e in ET.fromstring(get("https://hasjob.co/feed")).iter(atom + "entry"):
        link = e.findtext(atom + "id")
        where = e.findtext(atom + "location") or ""
        yield dict(id="hasjob:" + link.rsplit("/", 1)[-1], company=link.split("/")[3], title=e.findtext(atom + "title"), offices="",
                   location="Remote, India" if "anywhere" in where.lower() else where, url=link, posted=e.findtext(atom + "published"), pay="",
                   text=text_of(e.findtext(atom + "content")))

BOARDS = {"greenhouse": greenhouse, "lever": lever, "ashby": ashby, "workable": workable, "ycombinator": ycombinator}
SITES = {"hasjob": hasjob, "himalayas": himalayas, "hackernews": hackernews, "jobicy": jobicy, "weworkremotely": weworkremotely, "adzuna": adzuna}
HIMALAYAS_PAGES = 6
SEARCHES = [dict(company="", board="himalayas", token=q) for q in (
    "ai engineer", "machine learning engineer", "llm engineer", "generative ai engineer", "agentic ai engineer",
    "forward deployed engineer", "ai platform engineer", "applied ai engineer", "founding engineer ai", "ai agent engineer")] + [
    dict(company="", board="ycombinator", token="india"), dict(company="", board="hasjob", token="latest")] + [dict(company="", board="hackernews", token="latest")] + [
    dict(company="", board="jobicy", token="india")] + [
    dict(company="", board="weworkremotely", token=c) for c in (
        "remote-back-end-programming-jobs", "remote-full-stack-programming-jobs", "remote-programming-jobs", "remote-devops-sysadmin-jobs")] + [
    dict(company="", board="adzuna", token=q) for q in ("ai engineer", "machine learning engineer", "generative ai", "llm", "forward deployed")]

# ---------- filtering ----------

def place(job, all_remote=False):
    """Return (rank, label). A higher rank is preferred; None means it is not open to India."""
    loc = job["location"]
    where = loc + " " + job["offices"]
    if REMOTE.search(loc) and INDIA.search(job["title"]):  # "Backend Engineer - India", located "Remote"
        return 3, "Remote, India"
    if INDIA.search(loc) or (INDIA.search(where) and not loc.strip()):
        if all_remote or REMOTE.search(loc):
            return 3, "Remote, India"
        if OTHER_CITY.search(loc):
            return 2, "India, outside Bengaluru"
        if BANGALORE.search(loc):
            return 0, "Bengaluru"
        return 2, "India, city not stated"
    if REMOTE.search(loc) and GLOBAL_REMOTE.search(loc):
        return 2, "Remote, worldwide or APAC (check India is allowed)"
    return None

def min_years(text):
    """Years asked for: a figure near the word 'experience', or one worded like '3+ years building' or '2-4 years in'."""
    found = []
    for m in YEARS.finditer(text):
        around = text[max(0, m.start() - 80): m.end() + 80].lower()
        asked = re.search(r"\d\s*(\+|plus|-|–|—|to)", m.group(0)) and re.match(
            r"\s*(,|of|in|as|building|working|developing|shipping|writing|designing|leading)\b|\s*,", text[m.end():])
        if ("experience" in around or asked) and 0 < int(m.group(1)) <= 20:
            found.append(int(m.group(1)))
    return max(found[:3]) if found else None

SKILLS = ["python", "fastapi", "langgraph", "langchain", "rag", "retrieval", "agent", "multi-agent", "mcp", "evaluation", "evals",
          "fine-tun", "lora", "prompt", "vector", "pgvector", "postgres", "redis", "kubernetes", "docker", "gcp", "opentelemetry",
          "observability", "guardrail", "human-in-the-loop", "typescript", "distributed", "hugging face", "llm", "tool calling"]

def skill_hits(text):
    """How many of the profile's skills a post mentions. Only for sorting out what to read first."""
    low = text.lower()
    return sum(1 for k in SKILLS if re.search(r"\b" + re.escape(k), low))

def same_job(company, title):
    """Match on the first word of the company, because sites add suffixes like 'Inc.' or 'Technologies'."""
    first = re.split(r"[^a-z0-9]+", company.lower().strip())[0]
    return first, re.sub(r"[^a-z0-9]", "", title.lower())

def age_days(posted):
    if not posted:
        return None
    try:
        when = datetime.fromisoformat(posted.replace("Z", "+00:00"))
    except ValueError:
        return None
    if when.tzinfo is None:
        when = when.replace(tzinfo=timezone.utc)
    return (datetime.now(timezone.utc) - when).days

GENERAL = re.compile(r"\b(software|backend|back-end|full[- ]?stack|platform|founding|product|research)\b.*\b(engineer|developer)\b|"
                     r"\bmember of technical staff\b|\bsde\b", re.I)

def too_old(job):
    limit = MAX_AGE_DAYS["Bengaluru" if job["place"] == "Bengaluru" else "elsewhere"]
    return job["age_days"] is not None and job["age_days"] > limit

def rank(job):
    """Bengaluru last; then newest week first; then remote before other cities; then newest day."""
    age = 999 if job["age_days"] is None else job["age_days"]
    return (job["place_rank"] == 0, age // 7, -job["place_rank"], age)

def title_ok(title, ai_first=False):
    """AI-first companies often advertise AI work under a plain engineering title."""
    if NOT_ROLE.search(title):
        return False
    return bool(ROLE.search(title) and ENGINEER.search(title)) or bool(ai_first and GENERAL.search(title))

# ---------- commands ----------

def load_companies():
    rows = []
    for path in (COMPANIES, MINE):
        if path.exists():
            with path.open(newline="") as f:
                rows += csv.DictReader(f)
    return rows

def avoided(company):
    """Never shown, whatever the job is."""
    name = re.sub(r"[^a-z0-9]", "", company.lower())
    return any(a in name for a in AVOID)

def write(path, text):
    """Replaces a file in one step, readable only by its owner."""
    tmp = path.with_name(path.name + ".new")
    tmp.touch(mode=0o600)
    tmp.write_text(text)
    os.replace(tmp, path)

def fetch(company, light=False):
    for attempt in range(1 if light else 2):
        try:
            return company, list({**BOARDS, **SITES}[company["board"]](company["token"], light)), None
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return company, [], "404"
            err = f"HTTP {e.code}"
        except Exception as e:  # network trouble or an unexpected response
            err = f"{type(e).__name__}: {e}"
        if not light:
            time.sleep(2)
    return company, [], err

def probe(names):
    known = {(c["board"], c["token"].lower()) for c in load_companies()}
    tries = [dict(company=n, board=b, token=n, ai_first="", all_remote="") for n in names for b in BOARDS if (b, n.lower()) not in known]
    added, found = [], []
    with ThreadPoolExecutor(12) as pool:
        for c, jobs, err in pool.map(lambda t: fetch(t, light=True), tries):
            here = [j for j in jobs if place(j)]
            if jobs:
                found.append(dict(company=c["company"], board=c["board"], jobs=len(jobs), here=len(here), match=sum(title_ok(j["title"]) for j in here)))
            if here:
                added.append(c)
    if added:
        rows = []
        if MINE.exists():
            with MINE.open(newline="") as f:
                rows = list(csv.DictReader(f))
        out = io.StringIO()
        w = csv.DictWriter(out, ["company", "board", "token", "ai_first", "all_remote"])
        w.writeheader()
        w.writerows(rows + added)
        write(MINE, out.getvalue())
    return dict(known=sorted({n for n in names if any(t == n.lower() for _, t in known)}), found=found, added=len(added))

# ---------- one posting ----------

LINKS = [("greenhouse", re.compile(r"greenhouse\.io/(?:v1/boards/)?([\w-]+)/jobs/(\d+)")), ("greenhouse", re.compile(r"greenhouse\.io/embed/job_app\?(?:.*&)?for=([\w-]+)&(?:.*&)?token=(\d+)")),
         ("lever", re.compile(r"lever\.co/([\w.-]+)/([0-9a-f-]{36})")), ("ashby", re.compile(r"ashbyhq\.com/([^/?#]+)/([0-9a-f-]{36})")),
         ("workable", re.compile(r"apply\.workable\.com/([\w-]+)/j/(\w+)")), ("workable", re.compile(r"apply\.workable\.com/()j/(\w+)"))]

def board_of(link):
    """(board, token, number) of a link to a posting."""
    return next(((b, urllib.parse.unquote(m[1]), m[2]) for b, r in LINKS for m in [r.search(link)] if m), None)

def read(link):
    """One posting as the search would have found it. Boards are asked for all their jobs, because that is what they offer."""
    known = board_of(link)
    if not known:
        return None
    board, token, number = known
    if board == "workable":
        token = token or board_of(final(f"https://apply.workable.com/j/{number}"))[1]  # a short link leaves out the company
        j = get_json(f"https://apply.workable.com/api/v2/accounts/{token}/jobs/{number}")
        loc = j.get("location") or {}
        job = dict(id=f"workable:{token}:{number}", company=token.replace("-", " ").title(), title=j["title"], offices="", url=link, posted=j.get("published"), pay="",
                   location=", ".join(filter(None, (loc.get("city"), loc.get("country")))) + (" (remote)" if j.get("remote") else ""),
                   text=text_of("\n".join(filter(None, (j.get("description"), "<h3>Requirements</h3>" + j["requirements"] if j.get("requirements") else "", "<h3>Benefits</h3>" + j["benefits"] if j.get("benefits") else "")))))
    else:
        job = next((j for j in BOARDS[board](token) if j["id"].endswith(":" + number)), None)
        if not job:
            return None
        job["company"] = next((c["company"] for c in load_companies() if c["board"] == board and c["token"].lower() == token.lower()), token.replace("-", " ").title() if token.islower() else token)
    where = place(job) or (1, job["location"] or "Place not stated")
    job.update(place_rank=where[0], place=where[1], age_days=age_days(job["posted"]), min_years=min_years(job["text"]), skills=skill_hits(job["text"]))
    return job

def questions(link):
    """What the form asks, as [{label, kind, options, required}]. Only from what a board publishes."""
    known = board_of(link)
    if not known:
        return []
    board, token, number = known
    out = []
    def add(label, kind, options=(), required=False):
        label = re.sub(r"\s+", " ", text_of(label)).strip(" *✱")
        if label:
            out.append(dict(label=label, kind=kind, options=[o for o in options if o], required=bool(required)))
    if board == "greenhouse":
        data = get_json(f"https://boards-api.greenhouse.io/v1/boards/{token}/jobs/{number}?questions=true")
        kinds = dict(input_file="file", textarea="long", multi_value_single_select="choice", multi_value_multi_select="many")
        for q in data.get("questions") or []:
            f = q["fields"][0]
            add(q["label"], kinds.get(f["type"], "text"), [v["label"] for v in f.get("values") or []], q.get("required"))
    elif board == "workable":
        kinds = dict(paragraph="long", boolean="choice", dropdown="choice", multiple="many", file="file")
        for part in get_json(f"https://apply.workable.com/api/v1/jobs/{number}/form"):
            for f in part.get("fields") or []:
                options = [o["value"] for o in f.get("options") or []] or (["Yes", "No"] if f["type"] == "boolean" else [])
                add(f["label"], kinds.get(f["type"], "text"), options, f.get("required"))
    elif board == "lever":
        page = get(f"https://jobs.lever.co/{token}/{number}/apply").decode()
        for m in re.finditer(r'<input type="hidden" value="([^"]*)" name="cards\[[^"]*baseTemplate\]"', page):
            for f in json.loads(html.unescape(m[1])).get("fields") or []:
                kind = {"textarea": "long", "multiple-choice": "choice", "dropdown": "choice", "multiple-select": "many", "file-upload": "file"}.get(f.get("type"), "text")
                add(f.get("text") or "", kind, [o.get("text") for o in f.get("options") or []], f.get("required"))
    return out

def run():
    JOBS.mkdir(parents=True, exist_ok=True)
    seen = json.loads(SEEN.read_text()) if SEEN.exists() else {}
    inbox = json.loads(INBOX.read_text()) if INBOX.exists() else []
    counts = dict(boards=0, jobs=0, new=0)
    problems, new, live, read_ok, stale = [], [], set(), set(), set()
    known = {same_job(j["company"], j["title"]): j for j in inbox}
    saved = {j["id"]: j for j in inbox}
    with ThreadPoolExecutor(16) as pool:
        for c, jobs, err in pool.map(lambda c: fetch(c, light=True), load_companies() + SEARCHES):
            if err and err != "404":
                c, jobs, err = fetch(c, light=True)  # one retry
            if err:
                problems.append(f"{c['company'] or c['token']} ({c['board']}): {err}")
                continue
            counts["boards"] += 1
            counts["jobs"] += len(jobs)
            if c["board"] in BOARDS and c["token"] != "india":
                read_ok.add(f"{c['board']}:{c['token']}:")
            live.update(j["id"] for j in jobs)
            for j in jobs:
                if not j.pop("any_title", False) and not title_ok(j["title"], bool(c.get("ai_first"))):
                    continue
                where = place(j, bool(c.get("all_remote")))
                if not where:
                    continue
                j.update(company=c["company"] or j["company"])
                if avoided(j["company"]):
                    continue
                j.update(place_rank=where[0], place=where[1], age_days=age_days(j["posted"]))
                key = same_job(j["company"], j["title"])
                if too_old(j):
                    stale.add(key)
                    continue
                if key in stale and c["board"] in SITES:  # a job site showing an old company post as new
                    continue
                if j["id"] in seen:
                    if j["id"] in saved:  # the company may have edited the post
                        saved[j["id"]].update(company=j["company"], text=j["text"] or saved[j["id"]]["text"])
                    continue
                same = known.get(key)
                if same:  # the same job posted once per city
                    seen[j["id"]] = datetime.now().date().isoformat()
                    if j["posted"] and same["posted"] and j["posted"][:10] < same["posted"][:10]:
                        same.update(posted=j["posted"], age_days=j["age_days"])
                    if where[0] > same["place_rank"]:
                        same.update(place_rank=where[0], place=where[1], url=j["url"])
                    if j["location"] not in same["location"]:
                        same["location"] += " | " + j["location"]
                    continue
                if not j["text"]:
                    j["text"] = full_text(j["id"])
                j["min_years"] = min_years(j["text"])
                j["skills"] = skill_hits(j["text"])
                known[key] = j
                new.append(j)
                seen[j["id"]] = datetime.now().date().isoformat()
    counts["new"] = len(new)
    kept = []
    def is_closed(job_id):
        return ":".join(job_id.split(":")[:2]) + ":" in read_ok and job_id not in live
    for j in inbox:
        j["age_days"] = age_days(j["posted"])
        j["skills"] = skill_hits(j["text"])
        j["min_years"] = min_years(j["text"])
        if not is_closed(j["id"]) and not too_old(j) and not avoided(j["company"]):
            kept.append(j)
    write(INBOX, json.dumps(sorted(kept + new, key=rank), indent=1, ensure_ascii=False))
    write(SEEN, json.dumps(seen, indent=0))
    # "watch" holds the jobs someone is applying to, which may have left the list long ago.
    return dict(counts, closed=[i for i in RULES.get("watch") or [] if is_closed(i)], problems=problems)

if __name__ == "__main__":
    command, rest = sys.argv[2] if len(sys.argv) > 2 else "", sys.argv[3:]
    commands = dict(run=lambda: run(), probe=lambda: probe(rest), read=lambda: read(rest[0]), questions=lambda: questions(rest[0]))
    if command not in commands or (command != "run" and not rest):
        sys.exit(__doc__)
    print(json.dumps(commands[command](), ensure_ascii=False))
