import AppKit
import PDFKit
import SwiftUI

/// A made-up resume that is laid out like a real one.
let asha = #"""
\documentclass[letterpaper,10pt]{article}
\usepackage[top=0.5in, bottom=0.5in, left=0.6in, right=0.6in]{geometry}
\usepackage{enumitem}
\usepackage[hidelinks]{hyperref}
\pagestyle{empty}
\newcommand{\resumeItem}[1]{\item{#1}}
\newcommand{\resumeSubheading}[4]{\item \textbf{#1} \hfill {#2} \\ \textit{#3} \hfill \textit{#4}}
\newcommand{\resumeProjectHeading}[2]{\item {#1} \hfill \textit{#2}}
\newcommand{\resumeSubHeadingListStart}{\begin{itemize}[leftmargin=0in, label={}]}
\newcommand{\resumeSubHeadingListEnd}{\end{itemize}}
\newcommand{\resumeItemListStart}{\begin{itemize}}
\newcommand{\resumeItemListEnd}{\end{itemize}}
\begin{document}

%----------HEADING----------
\begin{center}
    {\LARGE \textbf{ASHA RAO}} \\[4pt]
    {\small AI Engineer $|$ Agents, Search \& Evaluation} \\[3pt]
    {\small Mysuru, India $|$ Open to Remote $|$ +91 90000 00000 $|$ \href{mailto:asha@example.com}{asha@example.com}} \\[3pt]
    {\small \href{https://asha.example.com}{asha.example.com} $|$ \href{https://github.com/example}{github.com/example} $|$ \href{https://www.linkedin.com/in/example}{linkedin.com/in/example}}
\end{center}
\vspace{-4pt}

%----------SUMMARY----------
\section{Summary}
Engineer with 2 years of Python services, and $\sim$40\% fewer failed jobs.

%----------TECHNICAL SKILLS----------
\section{Technical Skills}
\begin{itemize}[leftmargin=0in, label={}]
  \item{\textbf{Languages:} Python, TypeScript, SQL}
  \item{\textbf{Data \& Storage:} PostgreSQL, Redis}
  \item{\textbf{AI Systems:} LangGraph, RAG}
\end{itemize}

%----------EXPERIENCE----------
\section{Experience}
\resumeSubHeadingListStart
  \resumeSubheading
    {Marigold Theatre}{Remote}
    {Engineer}{Oct 2024 -- Present}
    \resumeItemListStart
      \resumeItem{\textbf{Agent Runtime:} Built agents that serve \textbf{1,200 students}.}
      \resumeItem{\textbf{Evaluation Harness:} Scored 300 answers each night.}
      \resumeItem{\textbf{Job Queue:} Runs slow work on PostgreSQL.}
    \resumeItemListEnd
\resumeSubHeadingListEnd

%----------PROJECTS----------
\section{Projects}
\resumeSubHeadingListStart

  % Kiteday hidden for now; uncomment to restore
%  \resumeProjectHeading
%    {\textbf{Kiteday}}{2023}
%    \resumeItemListStart
%      \resumeItem{Old.}
%    \resumeItemListEnd

  \resumeProjectHeading
    {\textbf{\href{https://github.com/example/fernway}{Fernway}} -- Queue for Slow Jobs}{2025}
    \resumeItemListStart
      \resumeItem{Hands a job over when a worker stops.}
    \resumeItemListEnd

  \resumeProjectHeading
    {\textbf{Crumb} -- Deploys}{2024}
    \resumeItemListStart
      \resumeItem{Ships \& rolls back.}
    \resumeItemListEnd

\resumeSubHeadingListEnd

%----------EDUCATION----------
\section{Education}
Mysuru University

\end{document}
"""#
let ashaToo = asha.replacingOccurrences(of: "Crumb", with: "Birdbook").replacingOccurrences(of: "Ships \\& rolls back.", with: "Finds notes.").replacingOccurrences(of: "AI Engineer $|$ Agents, Search \\& Evaluation", with: "Backend Engineer")
/// A program that prints what it was asked with, and answers with a file.
func play(_ path: String, _ script: String) { write(path, "#!/bin/bash\n" + script + "\n"); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }

extension Parts {
    static func jobs() {
        func job(_ s: String) -> Job? { try? JSONDecoder().decode(Job.self, from: Data(s.utf8)) }
        let h = job(#"{"id":"hackernews:1","company":"Acme","title":"Acme | AI Engineer | Remote | $100k","url":"u","place":"Remote, worldwide or APAC (check India is allowed)","place_rank":2,"pay":null,"posted":"2026-12-01T10:00:00Z","min_years":null,"text":"x","skills":4}"#)
        equal(h?.title, "AI Engineer", "The role from a title with everything in it"); equal(h?.place, "Remote, worldwide or APAC", "The place"); equal(h?.posted, Day("2026-12-01"), "The day"); equal(h?.years, nil, "No years")
        equal(job(#"{"id":"a","company":"B","title":"Backend | Platform"}"#)?.title, "Backend, Platform", "A title with a line in it"); check(job("{}") == nil, "Not a job")
        let l = [("a", 0, 1), ("b", 3, 9), ("c", 2, 1), ("d", 3, 3)].map { Job(id: $0.0, company: "x", title: "y", rank: $0.1, posted: Day.today.adding(-$0.2)) }
        equal(l.sorted { $0.order().lexicographicallyPrecedes($1.order()) }.map(\.id), ["d", "c", "b", "a"], "This week's first, remote before a city, and Bengaluru at the end"); check(l[0].order(tier: 1).lexicographicallyPrecedes(l[0].order(tier: 2)) && l[0].order(tier: 2).lexicographicallyPrecedes(l[0].order()), "A better tier first when the rest is the same")
        for (u, f) in [("https://jobs.ashbyhq.com/acme/1?x=1", "https://jobs.ashbyhq.com/acme/1/application"), ("https://jobs.lever.co/acme/1", "https://jobs.lever.co/acme/1/apply"), ("https://jobs.lever.co/acme/1/apply", "https://jobs.lever.co/acme/1/apply"), ("https://apply.workable.com/acme/j/A1/", "https://apply.workable.com/acme/j/A1/apply/"), ("https://job-boards.greenhouse.io/a/jobs/1", "https://job-boards.greenhouse.io/a/jobs/1")] { equal(Job(id: "x", company: "", title: "", url: u).form, f, "The form of \(u)") }

        for (s, short, most) in [("INR 2400000 to 3200000 annual", "₹24 to 32 LPA", 32), ("₹20L - ₹35L", "₹20 to 35 LPA", 35), ("20-30 LPA", "₹20 to 30 LPA", 30), ("Rs 20000000 - Rs 80000000 (ie INR 20-80 LPA)", "₹20 to 80 LPA", 80), ("₹25,00,000 a year (25 LPA)", "₹25 LPA", 25), ("INR 2500000 plus 10% bonus", "₹25 LPA", 25), ("$120K – $160K", "$120k to 160k a year", 136), ("USD 50 to 70 hourly", "$96k to 134k a year", 114), ("INR 150000 a month", "₹18 LPA", 18), ("€60,000", "€60k a year", 57), ("Competitive", "Competitive", nil), ("", "", nil)] as [(String, String, Int?)] { equal(Pay.short(s), short, "Pay as in \"\(s)\""); equal(Pay.lakhs(s).map { Int($0.rounded()) }, most, "Its most in lakhs") }
        var r = JobRules(); r.minimum = 30; r.maxYears = 5; r.avoid = ["Old Employer"]
        equal(r.outside(Job(id: "", company: "", title: "", pay: "INR 1000000 to 1400000", years: 3)), "Pays up to 14 LPA", "Too little"); equal(r.outside(Job(id: "", company: "", title: "", years: 8)), "Asks for 8+ years", "Too many years"); equal(r.outside(Job(id: "", company: "", title: "", years: 5)), nil, "Nothing said about pay"); equal(r.outside(Job(id: "", company: "", title: ""), Verdict(pay: "₹12 LPA")), "Pays up to 12 LPA", "Pay that Claude found in the text")
        check(r.avoids("Old Employer, Inc.") && !r.avoids("Older"), "Companies that are never shown"); equal((try? JSONDecoder().decode(JobRules.self, from: Data("{}".utf8))) == nil, true, "Rules have every field")

        // How companies rank.
        for (n, t) in [("Google", 1), ("Meta Platforms, Inc.", 1), ("Meta Infotech", nil), ("The D. E. Shaw Group", 1), ("D.E. Shaw India Private Limited", 1), ("Red Hat, Inc", 2), ("Booking.com", 1), ("booking", 1), ("GitHub", 1), ("Lumenfjord", nil), ("", nil), ("India", nil)] as [(String, Int?)] { equal(Tiers.all.of(n), t, "The tier of \"\(n)\"") }
        check(Tiers.all.companies.count > 200 && Tiers.all.companies.allSatisfy { Tiers.all.of($0.name) == $0.tier && ($0.look.isEmpty || URL(string: $0.look)?.scheme == "https") }, "Every company has its own tier"); equal(Tiers("").of("Google"), nil, "No list")
        var k = JobRules(); equal(k.tier("Google"), 1, "The list that comes with the app"); k.set(2, for: "Google LLC"); equal(k.tier("Google"), 2, "Yours goes first"); k.set(nil, for: "Google"); equal(k.tier("Google"), nil, "Or none"); k.set(1, for: "Google"); equal(k.tiers, nil, "Back to the list"); k.set(1, for: "Acme"); equal(k.tier("ACME, Inc."), 1, "One that isn't on it")
        equal((try? JSONDecoder().decode(JobRules.self, from: JSONEncoder().encode(k)))?.tier("acme"), 1, "Kept"); check(Job(id: "a", company: "", title: "", rank: 3).order()[1] == 3, "Without a date it counts as three weeks old")

        let u = "0f0e0d0c-1111-2222-3333-444455556666"
        for (a, n) in [("https://tide.wd5.myworkdayjobs.com/en-US/Jobs/job/Pune/AI-Engineer_J1/apply", "AI-Engineer_J1"), ("https://tide.wd5.myworkdayjobs.com/Jobs/job/AI-Engineer_J1-2?a=b", "AI-Engineer_J1-2"), ("https://ats.rippling.com/tide/jobs/\(u)/apply", u), ("https://jobs.apple.com/en-in/details/200699236-1052/ai", "200699236-1052"), ("https://www.amazon.jobs/en/jobs/10632950/x", "10632950"), ("https://www.google.com/about/careers/applications/jobs/results/88935756050899654-ai", "88935756050899654"), ("https://www.atlassian.com/company/careers/details/27430", "27430"),
                       ("https://apply.careers.microsoft.com/careers/job/1970393557045191?hl=en", "1970393557045191"), ("https://a.oraclecloud.com/hcmUI/CandidateExperience/en/sites/CX_1/job/354450", "354450"), ("https://enterpriseplatform.dell.com/hcmUI/CandidateExperience/en/sites/careers/job/9", "9"), ("https://jobs.intuit.com/job/bengaluru/ai/27595/104688456528", "104688456528"), ("https://job-boards.greenhouse.io/x/jobs/4567890", "4567890"), ("https://x.com/careers?gh_jid=4567890", "4567890"), ("https://boards.greenhouse.io/embed/job_app?for=x&token=4567890", "4567890"), ("https://jobs.lever.co/x/\(u)/apply", u), ("https://jobs.ashbyhq.com/x/\(u)", u), ("https://apply.workable.com/acme/j/ABC123/apply/", "ABC123"), ("https://apply.workable.com/j/ABC123", "ABC123"), ("https://example.com/jobs/1", nil)] as [(String, String?)] { equal(Link.number(a), n, "The number in \(a)") }
        let g = Job(id: "greenhouse:x:4567890", company: "X", title: "", url: "https://x.com/jobs/ai"); check(Link.same("https://job-boards.greenhouse.io/x/jobs/4567890#app", g) && Link.same("https://x.com/jobs/ai/apply?a=1", g) && !Link.same("https://job-boards.greenhouse.io/x/jobs/4567891", g) && !Link.same("", g), "The same posting under another address")
        check(Link.isByHand("https://in.linkedin.com/jobs/1") && Link.isByHand("https://www.naukri.com/x") && !Link.isByHand("https://notlinkedin.com") && !Link.isByHand("https://jobs.lever.co/linkedin.com"), "Sites where everything is done by hand")

        equal(Post.parts(Sample.post).map(\.kind), ["do", "ask", "nice", "offer", "about", "small"], "The parts of a post, the work first"); equal(Post.parts(Sample.post).first?.lines.count, 3, "With their lines")
        equal(Post.parts("We make boats.\nResponsibilities:\n- Row\n- Steer\nRequirements:\n- Arms").map { $0.kind + "\($0.lines.count)" }, ["do2", "ask1", "about1"], "A post without real headings"); equal(Post.parts(""), [], "No post")
        equal(Claims.unproven("Cut 1,200 jobs by 45% with Kafka and Python, see https://x.com/99", mine: "Python, 1200 jobs", post: "Kafka wanted"), ["45", "Kafka"], "Numbers and tools that aren't in the resumes")
        equal(Claims.unproven("I haven't used Kafka or Airflow. I never ran 70 Spark jobs.\nI built it with Flink", mine: "", post: ""), ["70", "Flink"], "Saying you haven't used something claims nothing")
        equal(Claims.unproven("Not only Kafka. I haven't used Spark, but I know Flink", mine: "", post: ""), ["Spark", "Kafka", "Flink"], "Unless there is more to it")
        check(Claims.unproven("I like JavaScript", mine: "TypeScript, Java", post: "") == ["JavaScript"] && Claims.unproven("Reaction", mine: "", post: "").isEmpty, "Whole words only")
    }

    static func answers() {
        let me = Sample.about, yn = ["Yes", "No"]
        func found(_ q: String, _ k: Question.Kind = .text, _ o: [String] = []) -> String { switch Answers.find(Question(q, o.isEmpty ? k : .choice, options: o), me) { case .value(let v, _): return v; case .you: return "you"; case .new: return "new" } }
        for (q, v) in [("First Name", "Asha"), ("Last name", "Rao"), ("Full name", "Asha Rao"), ("Name", "Asha Rao"), ("Your legal name", "new"), ("Email address", "asha@example.com"), ("Phone number", "+91 90000 00000"), ("LinkedIn Profile URL", me.linkedin), ("GitHub", me.github), ("Portfolio URL", me.website), ("Current location (city, country)", "Mysuru, India"), ("What is your current location?", "Mysuru, India"), ("City", "Mysuru"), ("Which country are you based in?", "India"),
                       // About someone else, or only sounding the same.
                       ("Name of your current employer", "new"), ("Full name of a referee", "new"), ("Emergency contact phone", "new"), ("Describe your experience with GitHub Actions", "new"), ("How did you hear about us? (LinkedIn, a friend)", "new"), ("Why do you want to work here?", "new"), ("How many years have you used Python?", "new"),
                       ("What is your notice period?", "30 days"), ("When can you start?", "30 days"), ("What are your salary expectations?", "24 to 28 LPA"), ("What is your current CTC?", "new"), ("What is your Current CTC (Fixed+ Variable) and Expected CTC?", "new"), ("Expected CTC and notice period", "Expected pay: 24 to 28 LPA, Notice: 30 days"), ("Preferred First Name", "Asha"), ("Are you willing to relocate?", "Yes, within India")] { equal(found(q), v, q) }
        for (q, v) in [("Are you authorised to work in India?", "Yes"), ("Are you legally authorized to work in the United States?", "you"), ("Are you legally authorized to work in the country where you are applying?", "you"), ("Are you eligible to work in the country in which you currently reside?", "Yes"), ("Will you now or in the future require visa sponsorship to work in India?", "No"), ("Will you require sponsorship?", "you"), ("Do you need a work permit to work in India?", "you"), ("Do you require sponsorship to be legally employed in India?", "you"), ("Can you work in India without sponsorship?", "Yes"),
                       ("Are you willing to relocate to Berlin?", "you"), ("Gender", "you"), ("Are you a veteran?", "you"), ("I agree to the privacy policy", "you"), ("Do you have a dog?", "new")] { equal(found(q, .choice, yn), v, q) }
        equal(found("Country", .choice, ["Iceland +354", "India +91", "Indonesia +62"]), "India +91", "The option that starts with the country"); equal(found("Are you authorised to work in India?", .choice, ["Yes, I am a citizen", "Yes, I have a permit", "No"]), "you", "Two that say yes")
        equal(found("Resume/CV", .file), "resume", "The resume"); equal(found("Cover Letter", .file), "letter", "The letter"); equal(found("Portfolio", .file), "new", "Another file"); equal(found("Gender", .text), "you", "Never guessed")
        var a = Sample.application, m = me; let q = Question("Which hours can you overlap with Oslo?"); a.answers[q.id] = "9 to 5"; equal(Answers.find(q, m, a), .value("9 to 5", "answered here"), "An answer for this job")
        m.answers.append(.init(question: "Gender", answer: "Woman")); equal(Answers.find(Question("Gender"), m), .value("Woman", "your standard answers"), "Only when you wrote it down yourself")
        equal(Answers.find(Question("Cover letter", .long), me, a), .value(a.letter, "the letter"), "The letter in a box")
        let r = About.read(asha); equal([r.first, r.last, r.email, r.phone, r.city, r.country, r.website, r.github, r.linkedin], ["Asha", "Rao", "asha@example.com", "+91 90000 00000", "Mysuru", "India", "https://asha.example.com", "https://github.com/example", "https://www.linkedin.com/in/example"], "Your details from the top of a resume")
    }

    static func tailor() {
        let p = Tailor.parts(asha); equal(p.headline, ["AI Engineer", "Agents, Search & Evaluation"], "The headline"); equal(p.summary, "Engineer with 2 years of Python services, and ~40% fewer failed jobs.", "The summary"); equal(p.skills, ["Languages", "Data & Storage", "AI Systems"], "Skill lines"); equal(p.lead, ["Agent Runtime", "Evaluation Harness", "Job Queue"], "Points of the latest job"); equal(p.projects, ["Fernway", "Crumb"], "Projects, without the hidden one")
        let f = Tailor.facts(asha); check(["asha@example.com", "90000", "linkedin", "ASHA"].allSatisfy { !f.contains($0) } && f.contains("1,200 students") && f.contains("PROJECTS"), "What Claude gets has no way to reach you"); check(!f.contains("\\") && !f.contains("{") && !f.contains("Kiteday"), "And no LaTeX")
        var a = Application(); a.headline = ["Data Engineer", "R&D"]; a.summary = "Cut costs by 40% & more."; a.skills = ["AI Systems", "Unknown"]; a.lead = ["job queue"]; a.projects = ["Birdbook", "Fernway"]
        guard let t = Tailor.make(asha, a, pool: [asha, ashaToo]) else { return check(false, "Makes a resume") }
        let n = Tailor.parts(t); equal(n.headline, a.headline, "Its headline"); equal(n.summary, a.summary, "Its summary"); equal(n.skills, ["AI Systems", "Languages", "Data & Storage"], "The named skills first, and none lost"); equal(n.lead, ["Job Queue", "Agent Runtime", "Evaluation Harness"], "The named point first"); equal(n.projects, ["Birdbook", "Fernway"], "A project from another resume")
        // All other lines are the same, word for word.
        let was = Set((asha + ashaToo).components(separatedBy: "\n")), new = t.components(separatedBy: "\n").filter { !was.contains($0) }; equal(new, ["    {\\small Data Engineer $|$ R\\&D} \\\\[3pt]", "Cut costs by 40\\% \\& more."], "Nothing else is new"); check(t.hasSuffix("\\end{document}") && t.contains("asha@example.com"), "It's complete")
        a.projects = ["Nothing"]; check(Tailor.make(asha, a, pool: [asha]) == nil && Tailor.make("\\section{Education}", a, pool: []) == nil, "Not with a project that isn't there")

        let j = Job(id: "greenhouse:x:1", company: "Lumenfjord & Co", title: "AI Engineer (Remote)", url: "https://x.com/1", text: Sample.post), me = Sample.about
        equal(JobWriter.slug(j), "lumenfjord-co-ai-engineer-remote", "The folder of a job"); equal(JobWriter.fileName(me, j), "Asha_Rao_Lumenfjord_Co", "The name of its file")
        let l = [JobWriter.Base(name: "AI", path: "/x/Frontend.tex", tex: asha), .init(name: "Software", path: "/x/S.tex", tex: ashaToo)], q = [Question("Used Kafka?", .choice, options: ["Yes", "No"], required: true), Question("Why us?", .long)]
        let ask = JobWriter.draftPrompt(j, l, q); check(["asha@example.com", "90000 00000", "24 to 28", "Notice", "linkedin.com"].allSatisfy { !ask.contains($0) }, "Claude isn't told your address, number, pay or notice"); check(ask.contains("1. Used Kafka? Options: Yes / No") && ask.contains("exactly 2 projects") && ask.contains("Birdbook"), "But what it needs")
        let d = JobWriter.application(["resume": "software", "headline": ["AI Engineer"], "summary": "2 years of Python and Kafka.", "skills": ["Languages", "Made up"], "lead": [], "projects": ["Crumb", "Made up"], "letter": ["One.", "Two 77."], "answers": [["n": 1, "answer": "Maybe", "hint": ""], ["n": 2, "answer": "", "hint": "They say nothing"], ["n": 9, "answer": "x", "hint": ""]], "checks": ["a"]], l, q, j)
        equal(d?.base, "Software", "Starts from the resume it chose"); equal(d?.projects, ["Crumb", "Fernway"], "A made-up project is left out, and another takes its place"); equal(d?.skills, ["Languages"], "And made-up skills"); equal(d?.answers, [:], "An answer that isn't one of the choices is left out"); equal(d?.hints[q[1].id], "They say nothing", "What it knows instead"); equal(d?.unproven, ["77", "Kafka"], "What isn't in the resumes is pointed out")
        check(JobWriter.application(["resume": "AI"], l, q, j) == nil, "Half an answer isn't one")
        let v = JobWriter.verdicts(["jobs": [["n": 1, "fit": "good", "why": " w ", "watch": "", "pay": ""], ["n": 5, "fit": "good"], ["n": 1, "fit": "odd"]]], [j]); equal(v, [j.id: Verdict(fit: .good, why: "w")], "What it made of the postings")
        if let d { let pdf = PDFDocument(data: LetterPage.pdf(JobWriter.letter(d, j, me), me)); equal(pdf?.pageCount, 1, "The letter is one page"); check(["Asha Rao", "Hi Lumenfjord & Co team,", "Two 77.", "asha@example.com"].allSatisfy { pdf?.string?.contains($0) == true }, "With all of its words") }
        var long = Application(); long.letter = (0..<90).map { "Paragraph \($0) of a letter that goes on for much too long." }.joined(separator: "\n\n"); let p2 = PDFDocument(data: LetterPage.pdf(JobWriter.letter(long, j, me), me)); check((p2?.pageCount ?? 0) > 1 && p2?.string?.contains("Paragraph 89") == true, "A long letter goes on to the next page")
        var x = Track(); x.applied = Day("2026-12-01"); check(JobWriter.followUp(j, x, me).contains("AI Engineer (Remote) role on 1 Dec"), "A follow-up")
    }

    /// Claude Code and the search, played by scripts.
    private static func jobsSetUp(_ n: Int = 6) -> JobsModel {
        let data = tmp + "/data/jobs", post = Sample.post.replacingOccurrences(of: "\n", with: "\\n")
        func line(_ i: Int) -> String { #"{"id":"greenhouse:acme:\#(1000000 + i)","company":"Company \#(i)","title":"AI Engineer \#(i)","url":"https://job-boards.greenhouse.io/acme/jobs/\#(1000000 + i)","place":"Remote, India","place_rank":3,"pay":"\#(i == 4 ? "INR 500000 to 600000" : "")","posted":"\#(Day.today.adding(-i).text)","min_years":\#(i == 5 ? "9" : "null"),"text":"\#(post)"}"# }
        write(tmp + "/found.json", "[" + (1...n).map(line).joined(separator: ",") + "]")
        write(tmp + "/finder.py", """
        import json, shutil, sys
        open("\(tmp)/finder.txt", "a").write(" ".join(sys.argv[1:]) + "\\n")
        c = sys.argv[2]
        if c == "run":
            shutil.copy("\(tmp)/found.json", sys.argv[1] + "/inbox.json")
            print(json.dumps(dict(boards=2, jobs=50, new=\(n), closed=["greenhouse:acme:1000001"], problems=["Slow (lever): HTTP 500"])))
        elif c == "questions": print(json.dumps([dict(label="First name", kind="text", options=[], required=True), dict(label="Used Kafka?", kind="choice", options=["Yes", "No"], required=True), dict(label="Why us?", kind="long", options=[], required=True), dict(label="Resume", kind="file", options=[], required=True)]))
        elif c == "read": print(json.dumps(dict(id="lever:acme:9", company="Found", title="Agent Engineer", url=sys.argv[3], place="Remote, India", place_rank=3, pay="", posted=None, min_years=None, text="x")))
        elif c == "probe": print(json.dumps(dict(known=[], found=[dict(company="acme", board="lever", jobs=9, here=2, match=1)], added=1)))
        """)
        setenv("PAPERWORK_FINDER", tmp + "/finder.py", 1)
        let verdicts = (1...n).map { #"{"n":\#($0),"fit":"\#($0 == 3 ? "no" : $0 == 2 ? "maybe" : "good")","why":"W\#($0)","watch":"","pay":""}"# }.joined(separator: ",")
        write(tmp + "/read.json", #"{"structured_output":{"jobs":[\#(verdicts)]}}"#)
        write(tmp + "/draft.json", #"{"structured_output":{"resume":"Frontend","headline":["AI Engineer"],"summary":"2 years of Python.","skills":["AI Systems"],"lead":["Job Queue"],"projects":["Crumb","Fernway"],"letter":["I build queues.","I live in Mysuru."],"answers":[{"n":1,"answer":"","hint":"Not on your resumes"},{"n":2,"answer":"I like queues.","hint":""}],"checks":["Kafka is nice to have"]}}"#)
        write(tmp + "/answers.json", #"{"structured_output":{"answers":[{"n":1,"answer":"From a friend of 5 years","hint":""}]}}"#)
        play(tmp + "/home/.local/bin/claude", "p=$(cat); case \"$*\" in *'\"headline\"'*) k=draft;; *'\"fit\"'*) k=read;; *) k=answers;; esac\necho \"$p\" > '\(tmp)/asked-'$k.txt; echo \"$@\" > '\(tmp)/arguments-'$k.txt; echo $k >> '\(tmp)/calls.txt'; cat '\(tmp)/'$k.json")
        write(tmp + "/resumes/Asha_Rao_Frontend.tex", asha)
        try? fm.createDirectory(atPath: data, withIntermediateDirectories: true)
        let m = JobsModel(); m.load(); m.resumeFolder = { tmp + "/resumes" }; m.about = Sample.about
        return m
    }
    private static func id(_ n: Int) -> String { "greenhouse:acme:\(1_000_000 + n)" }

    static func search() {
        let m = jobsSetUp(); check(m.inbox.isEmpty && m.needs.isEmpty, "Nothing at first"); m.look(); check(m.work == nil, "No search before it's switched on")
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date()), now = c.hour! * 60 + c.minute!
        m.rules = JobRules(on: true, times: [now, now], perDay: 0, minimum: 30, maxYears: 5, avoid: ["Company 6"])
        var other = m.rules; other.times = nil; m.rules = other; m.look(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date())!); check(m.work == nil, "Not before its time"); other.times = [now, now]; m.rules = other
        m.look(); check(m.work == .search, "Searches when it's time"); check(wait { m.work == nil && m.last.searched != nil && m.track(id(1)).verdict != nil }, "Finds jobs, and Claude reads them")
        equal(m.last.read, 50, "How many it looked at"); equal(m.last.problems.count, 1, "What didn't answer"); equal(m.inbox.count, 6, "What it found")
        equal(m.groups.map { "\($0.name) \($0.jobs.map { $0.company.suffix(1) }.joined())" }, ["Good fit 1", "Maybe 2", "Doesn't fit 345"], "By how well they fit. Too little pay, too many years and a company to avoid aren't offered"); equal(m.unread, [], "All are read")
        let asked = text(tmp + "/asked-read.txt"); check(asked.contains("AI Engineer 1 at Company 1") && !asked.contains("Company 4") && !asked.contains("Company 6") && !asked.contains("asha@example.com"), "Only those that can fit are read, without your address"); check(text(tmp + "/arguments-read.txt").contains("--tools  --"), "Claude gets no tools")
        equal(m.needs.map(\.text), ["1 new job fits you"], "It says so once"); check(m.needs.first?.title == "Time to apply" && m.needs.first?.at != nil, "As a note"); m.looked(); equal(m.needs, [], "Until you look")
        let n = text(tmp + "/finder.txt").components(separatedBy: "\n").count; m.look(); check(m.work == nil && text(tmp + "/finder.txt").components(separatedBy: "\n").count == n, "Once at each time")
        other.times = [now, (now + 60) % 1440]; m.rules = other; m.look(Date().addingTimeInterval(3661)); check(m.work == .search, "And at the second time"); check(wait { m.work == nil } && m.needs.isEmpty, "Which says nothing when there is nothing new and nothing to apply to"); other.times = [now, now]; m.rules = other
        // Kept after a restart.
        m.show(.new); m.order = .newest; let again = JobsModel(); again.load(); equal(again.order, .newest, "The order is remembered"); m.order = .best; equal(again.tracks, m.tracks, "The same after a restart"); equal(again.rules, m.rules, "Its rules too"); equal((try? fm.attributesOfItem(atPath: tmp + "/data/jobs/tracks.json"))?[.posixPermissions] as? Int, 0o600, "Only you can read it")

        // Working through the list, and undo.
        m.show(.new); equal(m.pick, id(1), "The best one is open"); m.move(id(1), .skipped); equal(m.pick, id(2), "The next one takes its place"); check(m.number(.new) == m.groups.filter { !$0.folded }.map(\.jobs.count).reduce(0, +) && m.number(.new) < m.shelves[.new]!.count, "Those that don't fit aren't counted"); equal(m.shelves[.past]?.map(\.id), [id(1)], "It went to Past"); m.undo(); check(m.pick == id(1) && JobsModel.shelf(m.track(id(1))) == .new, "Undo")
        m.star(id(2)); equal(m.shelves[.new]?.first?.id, id(2), "One with a star comes first"); m.star(id(2)); equal(m.tracks[id(2)]?.star, nil, "And goes back")
        do {
            let s = JobsModel(); s.isSample = true; s.rules = JobRules(on: true, minimum: 20)
            func j(_ n: Int, _ c: String, days: Int?, pay: String = "", years: Int? = nil, rank: Int = 3, _ f: (inout Track) -> Void = { _ in }) -> Job { var t = Track(); t.verdict = Verdict(fit: .good); f(&t); let x = Job(id: "s\(n)", company: c, title: "T", rank: rank, pay: pay, posted: days.map { Day.today.adding(-$0) }, years: years); t.job = x; s.tracks[x.id] = t; return x }
            s.fill([j(1, "beta", days: 9, pay: "INR 2500000 to 3000000 annual", years: 4), j(2, "Alpha", days: 1, years: 2, rank: 2), j(3, "Delta", days: 3, pay: "USD 90000 to 120000 annual"), j(4, "Gamma", days: nil, years: 0, rank: 0) { $0.verdict!.pay = "₹40 LPA" }, j(5, "Echo", days: 5) { $0.star = true }, j(6, "Low", days: 0, pay: "INR 900000 annual") { $0.verdict!.fit = .maybe }])
            func list(_ o: Order) -> String { s.order = o; return s.groups.filter { !$0.folded }.flatMap(\.jobs).map { String($0.id.dropFirst()) }.joined() }
            s.show(.new); equal(s.order, .best, "The best first, to begin with"); let best = list(.best), shelf = s.shelves[.new]
            equal(list(.newest), "52314", "Newest, with a star on top and without a date at the end"); equal(list(.pay), "5341" + "2", "Highest pay in any currency, also when only Claude found it"); equal(list(.years), "5421" + "3", "Fewest years asked"); equal(list(.remote).suffix(1), "4", "Remote first"); equal(list(.company), "52134", "By name, whatever the capitals")
            check(s.fact(s.job("s1")!).isEmpty, "Nothing to add to a name"); s.order = .years; equal([1, 4, 3].map { s.fact(s.job("s\($0)")!) }, ["4+ years", "No experience asked", ""], "The row shows what it is sorted by"); equal(s.shelves[.new], shelf, "What is prepared by itself doesn't depend on it"); equal(s.groups.map(\.name), ["Good fit", "Doesn't fit"], "And how well they fit comes first"); equal(list(.best), best, "And back")
            // By tier: beta and Echo have none.
            s.rules.tiers = ["gamma": 1, "alpha": 2, "delta": 2, "low": 1]; equal(list(.tier), "54321", "Tier 1 first, with a star on top and the best first in each")
            s.only = 2; equal(list(.best), "324", "Only tier 1 and 2"); s.only = 1; equal(list(.best), "4", "Only tier 1"); equal(s.number(.new), 5, "The number on top stays"); equal(s.shelves[.new], shelf, "What is prepared by itself doesn't depend on that either")
            s.tracks["s2"]!.verdict = nil; s.fill(s.shelves[.new]!.map { var x = $0; x.text = "Boats"; s.tracks[x.id]!.job = x; return x }); equal(s.unread.map(\.id), ["s2"], "One to read"); check(s.toRead.isEmpty, "Claude reads what you see"); s.only = 2; equal(s.toRead.map(\.id), ["s2"], "And now it is there")
            s.tracks["s2"]!.stage = .applied; s.only = 1; s.show(.applied); equal(list(.latest), "2", "What you applied to is always shown"); s.show(.new); s.tracks["s2"]!.stage = .open; s.tracks["s2"]!.verdict = Verdict(fit: .good); s.only = nil; equal(list(.best), best, "All companies again")
            // By when it was posted. Gamma doesn't say, and Echo has a star.
            s.within = 1; equal(list(.best), "2", "Posted since yesterday"); check(s.hidden == (4, 1), "Says how many are hidden, and how many of them have no date"); equal(s.number(.new), 5, "The number on top stays"); equal(s.shelves[.new]?.map(\.id), shelf?.map(\.id), "What is prepared by itself doesn't depend on the date either")
            s.within = 3; equal(Set(list(.best)), Set("23"), "In three days"); s.within = 7; equal(list(.newest), "523", "In a week, sorted as you like"); s.only = 2; equal(Set(list(.best)), Set("23"), "Together with the tier"); check(s.hidden == (3, 1), "Both are counted"); s.only = nil
            s.show("s2"); s.within = 1; equal(s.pick, "s2", "What is open stays when it's in the list"); s.show("s1"); s.within = 3; check(["s2", "s3"].contains(s.pick), "Or the first one is opened"); s.only = 1; equal(s.pick, nil, "Or none"); check(s.groups.allSatisfy(\.folded) && s.hidden.all == 5, "Nothing left that fits, and it says so")
            s.show(.ready); equal(s.within, nil, "Each list has its own"); s.show(.applied); check(!s.isNarrowed && s.hidden == (0, 0), "What you applied to is always shown"); s.show(.new); equal(s.within, 3, "Remembered"); s.showAll(); equal(list(.best), best, "Everything again"); check(s.hidden == (0, 0), "Nothing is hidden")
            for (n, q) in [(1, 2), (2, 0), (3, 1)] { s.tracks["s\(n)"]!.application = { var a = Application(); a.questions = (0..<q).map { Question("Why \($0)?", .long, required: true) }; return a }() }; s.tracks["s2"]!.closed = true
            s.show(.ready); equal(s.order, .best, "Each list has its own"); equal(list(.answers), "312", "Fewest to answer, and what is closed at the end"); s.show(.new); equal(s.order, .best, "Remembered for each"); s.show(.ready); equal(s.order, .answers, "Still"); s.order = .next; equal(s.order, .best, "Not what a list doesn't have")
            for (n, d) in [(1, 6), (2, -2), (3, 1)] { s.tracks["s\(n)"]!.stage = .interview; s.tracks["s\(n)"]!.interview = Day.today.adding(d) }; s.show(.talks); equal(s.order, .next, "Interviews begin with the next"); equal(list(.next), "312", "And those that were come last")
            for (n, d) in [(1, 6), (2, -2), (3, 1)] { s.tracks["s\(n)"]!.stage = .applied; s.tracks["s\(n)"]!.followUp = Day.today.adding(d) }; s.show(.applied); equal(list(.followUp), "231", "Whom to write to first"); check(s.fact(s.job("s3")!).hasPrefix("Follow up "), "With the day")
        }
        do {
            // Sites write the time in different ways, and some only the day.
            func read(_ p: String) -> Job { try! Files.decoder.decode(Job.self, from: Data(#"{"id":"a","company":"b","title":"c","posted":"\#(p)"}"#.utf8)) }
            let t = Date(timeIntervalSince1970: 1_798_000_000), iso = ISO8601DateFormatter(), z = iso.string(from: t), plus = String(z.dropLast())
            for s in [z, plus + "+00:00", plus + ".123+00:00", plus + ".123456+00:00", plus + ".5Z"] { equal(read(s).time, t, "The time in \(s)") }
            iso.timeZone = TimeZone(secondsFromGMT: -5 * 3600); let far = read(iso.string(from: t)); equal(far.time, t, "In another time zone"); equal(far.posted, Day(t), "On the day it was here")
            check(far.isWithin(1, t.addingTimeInterval(86_399)) && !far.isWithin(1, t.addingTimeInterval(86_401)) && far.isWithin(3, t.addingTimeInterval(86_401)), "24 hours to the minute")
            equal(try! Files.decoder.decode(Job.self, from: Files.encoder.encode(far)), far, "Kept when it is saved")
            let d = read("2026-12-20"), noon = Day("2026-12-21")!.date.addingTimeInterval(12 * 3600); check(d.time == nil && d.posted == Day("2026-12-20") && d.isWithin(1, noon) && !d.isWithin(1, noon.addingTimeInterval(86_400)) && d.isWithin(3, noon.addingTimeInterval(86_400)), "Only a day: today and yesterday"); let none = read(""); check(none.posted == nil && !none.isWithin(30), "Without a date it isn't in any")
            equal(Posted.all.map(Posted.name), ["Any time", "Last 24 hours", "Last 3 days", "Last week", "Last month"], "What you can choose")
            m.show(.new); m.within = 7; let again = JobsModel(); again.load(); equal(again.within, 7, "Kept after a restart"); m.within = nil
        }
        m.add("https://jobs.lever.co/acme/0f0e0d0c-1111-2222-3333-444455556666", company: "", title: "", text: ""); check(wait { m.job("lever:acme:9") != nil }, "Added from a link"); m.add("https://www.linkedin.com/jobs/view/1", company: "", title: "", text: ""); equal(m.note?.isProblem, true, "LinkedIn isn't read"); m.add("https://www.linkedin.com/jobs/view/1", company: "Pasted", title: "Engineer", text: "The post"); equal(m.job("own:https://www.linkedin.com/jobs/view/1")?.place, "On linkedin.com", "Its text can be pasted"); m.addCompany("Acme"); check(wait { m.note?.text == "Added Acme. It has 2 jobs you could do from India" }, "Added a company")
        // What Claude says when it can't.
        m.edit(id(1)) { $0.verdict = nil }; play(tmp + "/home/.local/bin/claude", "echo '{\"is_error\":true,\"result\":\"You have hit your limit\"}'; exit 1"); m.read(); check(wait { m.work == nil } && m.trouble == "Claude has no usage left", "Says that Claude has no usage left"); play(tmp + "/home/.local/bin/claude", "sleep 20"); let t = Date(); m.read(); _ = wait(0.4) { false }; m.stop(); check(wait(5) { m.work == nil } && t.timeIntervalSinceNow > -8 && m.trouble.isEmpty, "Reading can be stopped")
        write(tmp + "/finder.py", "import sys; sys.exit(1)"); m.search(); check(wait { m.work == nil } && m.note?.isProblem == true && m.inbox.count == 6, "A search that fails loses nothing")
    }

    static func prepare() {
        guard Tool.path("tectonic") != nil else { return print("skip  tectonic isn't installed") }
        let m = jobsSetUp(3); if case .success(let d) = Resume.build(asha, name: "a.tex") { try! d.write(to: URL(fileURLWithPath: tmp + "/resumes/Asha_Rao_Frontend.pdf")) } else { return check(false, "Builds the made-up resume") }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date()), now = c.hour! * 60 + c.minute!; m.rules = JobRules(on: true, times: [now, now], perDay: 1, maxYears: 5)
        m.look(); check(wait(90) { m.work == nil && m.queue.isEmpty && m.track(id(1)).application != nil }, "Finds, reads and prepares the best one by itself"); equal(m.tracks.values.filter { $0.application != nil }.count, 1, "And not more than you said"); equal(m.needs.map(\.text), ["1 application to check"], "It says so")
        guard let a = m.track(id(1)).application else { return check(false, "There is an application") }
        let dir = tmp + "/data/jobs/files/" + a.folder; equal(a.pdf, "Asha_Rao_Company_1.pdf", "The name of the resume"); equal(Resume.pages(at: dir + "/" + a.pdf), 1, "It's as long as yours"); let s = PDFDocument(url: URL(fileURLWithPath: dir + "/" + a.pdf))?.string ?? ""; check(s.contains("2 years of Python.") && (s.range(of: "Crumb")?.lowerBound ?? s.endIndex) < (s.range(of: "Fernway")?.lowerBound ?? s.startIndex), "With the new words, and the projects in the new order"); equal(text(tmp + "/resumes/Asha_Rao_Frontend.tex"), asha, "Your resume is as it was")
        equal(m.asked(id(1)).filter(JobsModel.isLeft).map(\.question.label), ["Used Kafka?"], "What is left to answer"); equal(a.hints[plain("Used Kafka?")], "Not on your resumes", "With what is known about it"); let q = text(tmp + "/asked-draft.txt"); check(q.contains("1. Used Kafka?") && !q.contains("First name") && !q.contains("asha@example.com"), "Claude isn't asked what is known already")
        // Changing it.
        m.show(id(1)); check(m.shelf == .ready && m.part == "answers", "It opens on the answers"); m.answer(id(1), Question("Used Kafka?"), "No"); check(m.asked(id(1)).allSatisfy { !JobsModel.isLeft($0) }, "Answered"); m.remember(Question("Used Kafka?"), "No"); equal(m.about.answers.last?.answer, "No", "For every form"); m.remember(Question("Used Kafka?"), "Yes"); equal(m.about.answers.filter { $0.question == "Used Kafka?" }.count, 1, "Only once")
        m.change(id(1)) { $0.summary = "3 years of Rust." }; check(wait(60) { !m.building.contains(id(1)) && m.track(id(1)).application?.unproven == ["3", "Rust"] }, "Built again after a change, and what isn't true stands out"); check(PDFDocument(url: URL(fileURLWithPath: dir + "/" + a.pdf))?.string?.contains("3 years of Rust.") == true, "With the change in it"); m.isFine(id(1)); equal(m.track(id(1)).application?.unproven, [], "Unless you say it's right")
        m.edit(id(1)) { $0.application?.questions.append(Question("How did you hear about us?")) }; m.draftAnswers(id(1)); check(wait { m.track(id(1)).application?.answers[plain("How did you hear about us?")] == "From a friend of 5 years" }, "Claude answers a question that came later"); equal(m.track(id(1)).application?.unproven, ["5"], "And its number stands out")
        // The letter as a file.
        var asked = "", goes: String? = tmp + "/letters/Mine.pdf"; try! fm.createDirectory(atPath: tmp + "/letters", withIntermediateDirectories: true); m.place = { asked = $0; return goes.map { URL(fileURLWithPath: $0) } }
        func saved() -> String { PDFDocument(url: URL(fileURLWithPath: tmp + "/letters/Mine.pdf"))?.string ?? "" }
        m.setLetter(id(1), "I make boats.\n\nAnd oars."); m.saveLetter(id(1)); equal(asked, "Asha_Rao_Company_1_Cover_Letter.pdf", "A name a company can use"); check(["Asha Rao", "Hi Company 1 team,", "I make boats.", "And oars."].allSatisfy { saved().contains($0) }, "The letter as a PDF"); equal(m.note?.text, "Saved Mine.pdf in letters", "And it says where")
        m.setLetter(id(1), "I make kites."); m.saveLetter(id(1)); check(saved().contains("kites") && !saved().contains("boats"), "With what was changed")
        goes = nil; m.note = nil; m.setLetter(id(1), "Nothing."); m.saveLetter(id(1)); check(saved().contains("kites") && m.note == nil, "Cancelled"); goes = tmp + "/nowhere/Mine.pdf"; m.saveLetter(id(1)); check(m.note?.isProblem == true, "It says when it can't be saved"); asked = ""; m.setLetter(id(1), " \n"); m.saveLetter(id(1)); check(asked.isEmpty && m.note?.text == "The letter is empty", "Not an empty one"); m.setLetter(id(1), "I make boats.")
        // Applying.
        m.move(id(1), .applied); let t = m.track(id(1)); check(t.applied == .today && t.followUp == Day.today.adding(7), "Applied today, with a reminder in a week"); equal(m.needs, [Model.Need(text: "Follow up with Company 1", page: "jobs", from: Day.today.adding(7))], "The reminder"); m.followedUp(id(1)); equal(m.needs.first?.text, "Still no reply from Company 1", "And one more after that"); m.move(id(1), .interview); m.edit(id(1)) { $0.interview = Day.today.adding(2) }; equal(m.needs.first?.from, Day.today.adding(1), "The day before an interview"); m.move(id(1), .rejected); equal(m.needs, [], "Then nothing")
        // Not while many are waiting.
        for n in 1...10 { m.tracks["w\(n)"] = { var t = Track(); t.application = Application(); t.verdict = Verdict(fit: n > 6 ? .maybe : .good); t.job = Job(id: "w\(n)", company: "W", title: "T"); return t }() }; m.show(.ready); equal(m.groups.map { "\($0.name) \($0.jobs.count)" }, ["Good fit 6", "Maybe 4"], "Many drafts are in groups"); m.last.searched = nil; m.last.prepared = [:]; m.edit(id(1)) { $0 = Track(); $0.verdict = Verdict(fit: .good) }; m.search(alone: true); check(wait { m.work == nil && m.last.searched != nil } && m.queue.isEmpty, "Nothing is prepared by itself while ten wait"); check(m.needs.first?.text.hasPrefix("10 applications to check") == true && m.needs.first?.at != nil, "But it says that they wait: \(m.needs.map(\.text))"); m.looked(); m.isSeen = { true }; m.search(alone: true); check(wait { m.work == nil } && m.needs.isEmpty, "Not while you are looking at them"); m.isSeen = { false }; m.edit("w1") { $0.stage = .applied; $0.applied = .today }; m.search(alone: true); check(wait { m.work == nil } && !m.needs.contains { $0.at != nil }, "And not when you applied to one today and nothing is new"); for n in 1...10 { m.tracks["w\(n)"] = nil }
        // A resume that gets too long gives up a project, never the page.
        var long = Application(); long.base = "Frontend"; long.projects = ["Big", "Long"]; func lines(_ n: Int) -> String { (0..<n).map { "Line \($0).}" }.joined(separator: "\n      \\resumeItem{") }
        func big(_ n: Int) -> [JobWriter.Base] { JobWriter.resumes(tmp + "/resumes") + [.init(name: "Big", path: tmp + "/none.tex", tex: asha.replacingOccurrences(of: "Crumb", with: "Big").replacingOccurrences(of: "{Fernway}", with: "{Long}").replacingOccurrences(of: "Ships \\& rolls back.}", with: lines(n)).replacingOccurrences(of: "Hands a job over when a worker stops.}", with: lines(n)))] }
        if case .success(let b) = JobWriter.build(long, m.job(id(2))!, m.about, big(17)) { equal(b.projects, ["Big"], "A project makes room"); equal(Resume.pages(at: tmp + "/data/jobs/files/\(b.folder)/\(b.pdf)"), 1, "And it stays one page") } else { check(false, "Builds a long one") }
        if case .failure(let e) = JobWriter.build(long, m.job(id(3))!, m.about, big(60)) { equal(e.text, "The resume gets 2 pages long. Choose a shorter project", "Or it says so") } else { check(false, "Never longer than yours") }
        // Stopping, and nothing left behind.
        play(tmp + "/home/.local/bin/claude", "sleep 20"); m.prepare([id(2), id(3)]); _ = wait(1) { false }; m.unqueue(id(3)); m.unqueue(id(2)); check(m.queue.isEmpty && !wait(1.5) { m.track(id(2)).application != nil }, "Preparing can be stopped"); m.resumeFolder = { "" }; m.prepare([id(2)]); check(m.queue.isEmpty && m.note?.isProblem == true, "Not without a resume")
        m.move(id(2), .applied); m.move(id(3), .applied); equal(m.note?.text, "Company 3: applied", "Applied to two")
    }

    static func helper() {
        let m = jobsSetUp(3); m.rules.on = true; Files.write("jobs/inbox.json", data: Data(text(tmp + "/found.json").utf8)); m.load()
        for n in [1, 2] { m.edit(id(n)) { t in t.application = Sample.application; t.application!.folder = "f\(n)"; t.application!.pdf = "Asha_Rao_\(n).pdf"; t.application!.form = "" } }; Files.write("jobs/files/f1/Asha_Rao_1.pdf", data: Data("%PDF".utf8))
        func ask(_ s: String) -> Helper.Reply { Helper.answer(try! JSONDecoder().decode(Helper.Asks.self, from: Data(s.utf8))) }
        let hello = ask(#"{"type":"hello","url":"https://job-boards.greenhouse.io/acme/jobs/1000002","title":""}"#); equal(hello.jobs?.map(\.id), [id(1), id(2)], "The jobs that are ready"); equal(hello.job, id(2), "And the one this form is for"); equal(ask(#"{"type":"hello","url":"https://example.com/form","title":"Join Company 1"}"#).job, id(1), "By the company in the title"); equal(ask(#"{"type":"hello","url":"https://example.com/form","title":""}"#).job, "", "Not when it isn't clear")
        Files.write("jobs/opened.json", ["job": id(2), "at": "\(Int(Date().timeIntervalSince1970))"]); equal(ask(#"{"type":"hello","url":"https://example.com/form","title":""}"#).job, id(2), "Or the one that was opened just now"); equal(ask(#"{"type":"hello","url":"https://example.com/form","title":"Company 1"}"#).job, id(1), "Unless the page says another")

        let r = ask(#"{"type":"fill","job":"\#(id(1))","url":"https://job-boards.greenhouse.io/acme/jobs/1000001","fields":[{"key":"a","label":"First Name","kind":"text","required":true},{"key":"b","label":"Resume/CV","kind":"file"},{"key":"c","label":"Cover Letter","kind":"file"},{"key":"d","label":"Gender","kind":"choice","options":["Woman","Man"]},{"key":"e","label":"Why do you want to make maps for cyclists?","kind":"long"},{"key":"f","label":"Your favourite tide?","kind":"text","required":true},{"key":"g","label":"I agree to the terms of use","kind":"many"},{"key":"h","label":"Nickname","kind":"text"}]}"#)
        check(r.values?.contains(.init(key: "a", value: "Asha")) == true && r.values?.count == 2, "What goes in"); equal(r.files?.map { "\($0.key) \($0.name)" }, ["b Asha_Rao_1.pdf", "c Asha_Rao_Company_1_Cover_Letter.pdf"], "The files"); equal(r.left?.map { "\($0.key) \($0.why)" }, ["d Only you answer this one", "f Needs an answer", "g Read it and tick it yourself", "h Not needed"], "What is left, and why")
        equal(ask(#"{"type":"fill","job":"\#(id(1))","url":"https://www.linkedin.com/jobs/1","fields":[]}"#).ok, false, "Never on LinkedIn"); equal(ask(#"{"type":"fill","job":"nope","fields":[]}"#).ok, false, "Not for a job that isn't there"); equal(ask(#"{"type":"open"}"#).ok, false, "Nothing else can be asked")
        check(fm.contents(atPath: tmp + "/data/jobs/tracks.json") != nil && m.track(id(1)).stage == .open, "Asking changes nothing"); m.takeEvents(); let q = m.track(id(1)).application!.questions.map(\.label); check(q.contains("Your favourite tide?") && !q.contains("Gender") && !q.contains("I agree to the terms of use"), "The app learns what the form asks"); equal(m.track(id(1)).application?.form, "https://job-boards.greenhouse.io/acme/jobs/1000001", "And where it is")
        equal(ask(#"{"type":"sent","job":"\#(id(1))"}"#).ok, true, "You sent it"); m.takeEvents(); equal(m.track(id(1)).stage, .applied, "So it's applied"); check((try? fm.contentsOfDirectory(atPath: tmp + "/data/jobs/events"))?.isEmpty == true, "Each message is used once")

        // As Chrome talks to it.
        func framed(_ s: String) -> Data { var n = UInt32(s.utf8.count).littleEndian; return Data(bytes: &n, count: 4) + Data(s.utf8) }
        write(tmp + "/in", ""); try! (framed(#"{"type":"hello","url":"","title":""}"#) + framed("nonsense")).write(to: URL(fileURLWithPath: tmp + "/in")); fm.createFile(atPath: tmp + "/out", contents: nil)
        Helper.run(FileHandle(forReadingAtPath: tmp + "/in")!, FileHandle(forWritingAtPath: tmp + "/out")!); let o = fm.contents(atPath: tmp + "/out") ?? Data(), n = Int(o.prefix(4).enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) })
        let first = try? JSONDecoder().decode(Helper.Reply.self, from: o.dropFirst(4).prefix(n)), second = try? JSONDecoder().decode(Helper.Reply.self, from: o.dropFirst(8 + n)); equal(first?.jobs?.map(\.id), [id(2)], "Answers in Chrome's form"); equal(second?.ok, false, "And survives nonsense")

        setenv("PAPERWORK_CHROME", tmp + "/chrome", 1); write(tmp + "/ext/manifest.json", "{}"); write(tmp + "/ext/form.js", "1"); check(!Helper.isConnected && Helper.connect(program: "/bin/ls", from: URL(fileURLWithPath: tmp + "/ext")) && Helper.isConnected, "Connects"); let j = (try? JSONSerialization.jsonObject(with: fm.contents(atPath: Helper.manifest) ?? Data())) as? [String: Any]; equal(j?["allowed_origins"] as? [String], ["chrome-extension://\(Helper.id)/"], "Only its own extension may ask"); equal(text(tmp + "/data/Chrome helper/form.js"), "1", "The extension is copied")
        write(tmp + "/ext/form.js", "2"); Helper.copy(URL(fileURLWithPath: tmp + "/ext")); equal(text(tmp + "/data/Chrome helper/form.js"), "2", "And updated"); Helper.disconnect(); check(!Helper.isConnected, "Disconnects")
        write(tmp + "/chrome/Local State", #"{"profile":{"info_cache":{"Default":{"name":"Asha","user_name":"asha@example.com"},"Profile 1":{"name":"Work"}}}}"#); equal(Helper.profiles().map { "\($0.folder): \($0.name)" }, ["Default: Asha (asha@example.com)", "Profile 1: Work"], "The profiles of Chrome")
    }
}
