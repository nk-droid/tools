import AppKit

/// Made-up data, for pictures and tests. Nothing in here is a real person or account.
enum Sample {
    static var details: Details {
        var d = Details()
        d.name = "Asha Rao"; d.address = "12 Lake View Road,\nIndiranagar, Mysuru - 570001"; d.phone = "+91 90000 00000"; d.email = "asha@example.com"; d.pan = "ABCDE1234F"
        d.billTo = "Northwind Learning\nCourse Office\n2nd Floor, Main Building\nChennai – 600001\nGST: 33ABCDE1234F1Z5"
        d.bank = "A/c Holder Name: Asha Rao\nAccount No: 000011112222\nBank Name: Example Bank\nBranch Name: MYSURU\nIFSC Code: EXMP0000001"
        d.declaration = "GST Declaration: According to section 22 or 24(ii)/(v) of the Central Goods and Services Tax Act, 2017, respectively, I am not liable to obtain registration as a normal taxpayer or a casual/non-resident taxable person."
        d.usualHours = 60; d.folder = "~/Documents/Invoices"; d.file = "Northwind Invoice {number}"; d.workFolders = ["~/work"]
        return d
    }
    static let today = Day("2026-12-18")!
    static func old() -> [Invoice] {
        func v(_ n: Int, _ d: String, _ s: String, _ r: [(String, Double)]) -> Invoice { Invoice(number: n, date: Day(d)!, start: Day(s)!, rows: r.map { Row(name: $0.0, hours: $0.1) }, imported: true) }
        return [v(7, "2026-10-18", "2026-09-18", [("Course Meetings", 8), ("Grading Portal", 30), ("Live Session (x2)", 4), ("Emails and small tasks", 9)]),
                v(8, "2026-11-18", "2026-10-18", [("Course Meetings", 10), ("Grading Portal", 26.5), ("Live Session (x3)", 6), ("Question Paper Review", 5), ("Emails and small tasks", 8)])]
    }
    static var log: WorkLog {
        var l = WorkLog(), p = home + "/work/"
        func add(_ d: String, _ n: String, _ m: Double, _ c: [String]) { l.days[d, default: [:]][p + n] = DayWork(minutes: m, commits: c) }
        add("2026-11-24", "grading-portal", 190, ["added late submissions", "added a page for appeals", "fixed totals with bonus marks"]); add("2026-11-25", "grading-portal", 260, ["added export to a sheet", "updated the marks page"])
        add("2026-12-03", "grading-portal", 340, ["added two reviewers for each paper"]); add("2026-12-09", "slot-booking", 280, ["added slots", "added a calendar view", "added emails for bookings", "added cancelling", "fixed double bookings"])
        add("2026-12-10", "slot-booking", 150, ["added a page for admins"])
        p = ""
        return l
    }
    static var meetings: [Meeting] {
        func m(_ i: Int, _ t: String, _ d: String, _ h: Double) -> Meeting { let s = Day(d)!.date.addingTimeInterval(17 * 3600); return Meeting(id: "m\(i)", title: t, start: s, end: s.addingTimeInterval(h * 3600)) }
        return [m(1, "Course Meetings", "2026-11-20", 1), m(2, "Course Meetings", "2026-11-27", 1.5), m(3, "Course Meetings", "2026-12-04", 1), m(4, "Course Meetings", "2026-12-11", 1.5), m(5, "Live Session", "2026-11-28", 2), m(6, "Live Session", "2026-12-12", 2)]
    }
    /// A signature written by nobody.
    static var signature: CGImage? {
        let c = CGContext(data: nil, width: 900, height: 260, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.textPosition = CGPoint(x: 30, y: 90)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Asha Rao", attributes: [.font: NSFont(name: "SnellRoundhand", size: 170) ?? .systemFont(ofSize: 150), .foregroundColor: NSColor(white: 0.24, alpha: 1)])), c)
        return c.makeImage().flatMap(OldInvoice.smooth)
    }

    @MainActor static func fill(_ m: Model, _ state: String) {
        m.isSample = true; m.profile.isSample = true
        m.details = details; m.signature = signature; m.invoices = old(); m.log = log; m.meetings = meetings; m.calendarOn = state != "calendar"; m.names = [home + "/work/grading-portal": "Grading Portal"]
        if state == "empty" { m.invoices = []; m.details = Details(); m.openID = nil; return }
        var v = Invoice(number: 9, date: today, start: Day("2026-11-18")!)
        m.invoices.append(v); m.openID = v.id; m.refresh()
        if state != "new" {
            for f in m.finds.prefix(2) { m.add(f) }
            m.addRow("Emails and small tasks"); m.edit { $0.rows[$0.rows.count - 1].hours = 7 }
        }
        if state == "old" { m.openID = m.invoices[1].id; m.refresh() }
        if state == "opened" { m.openedFind = m.finds.first?.id }
        if state == "many" { m.edit { v in v.rows += (1...16).map { Row(name: "Another piece of work that was done, number \($0)", hours: Double($0)) } } }
        if ["saved", "sync"].contains(state) { v = m.open!; m.edit { $0.saved = .init(at: today.date, file: "~/Documents/Invoices/Northwind Invoice 09.pdf", number: 9, date: v.date, rows: v.rows) } }
        if state == "sync" { m.log.days["2026-12-15"] = [home + "/work/grading-portal": DayWork(minutes: 95, commits: ["added comments on answers", "fixed the sheet export"])]; m.log.days["2026-12-16"] = [home + "/work/slot-booking": DayWork(minutes: 130, commits: ["added reminders"])]; m.refresh() }
        if state == "wrong" { m.addRow("Question Paper Review"); m.savePDF() }
        profile(m.profile, state); jobs(m.jobs, state)
    }

    // MARK: Jobs

    static var about: About {
        var a = About(first: "Asha", last: "Rao", email: "asha@example.com", phone: "+91 90000 00000", city: "Mysuru", country: "India", linkedin: "https://www.linkedin.com/in/example", github: "https://github.com/example", website: "https://asha.example.com")
        a.answers = [("Notice period", "30 days"), ("Expected salary", "24 to 28 LPA"), ("Authorised to work in India without sponsorship", "Yes"), ("Willing to relocate", "Yes, within India")].map { .init(question: $0.0, answer: $0.1) }
        return a
    }
    static let post = """
    # About us
    Lumenfjord makes software that finds leaks in city water networks. We are 40 people in six countries, and all of us work from home.
    # What you'll do
    • Build the services that take in readings from 200,000 sensors
    • Turn a trained model into something an operator can rely on at night
    • Own what you build, from the first design to the alerts
    # What we look for
    • Three years or more with Python in production
    • Experience with PostgreSQL and job queues
    • Clear writing, because most of our decisions are written down
    # Nice to have
    • Kafka, or another stream processor
    # What we offer
    • A budget for your desk, and 30 days off
    # Equal opportunity
    We hire people of every background.
    """
    static func job(_ n: Int, _ company: String, _ title: String, _ place: String, _ rank: Int, _ days: Int, _ pay: String = "", years: Int? = nil) -> Job { Job(id: "greenhouse:sample:\(n)", company: company, title: title, url: "https://job-boards.greenhouse.io/sample/jobs/\(10_000 + n)", place: place, rank: rank, pay: pay, posted: Day.today.adding(-days), years: years, text: post) }
    static var application: Application {
        var a = Application(); a.base = "AI Engineer"; a.headline = ["Python Engineer", "Data Services", "LLM Evaluation"]
        a.summary = "Engineer with two years of Python services in production, from job queues to the models behind them. Built a queue that hands work over when a machine stops."
        a.projects = ["Tidepool", "Harbor"]; a.lead = []; a.skills = []; a.form = "https://job-boards.greenhouse.io/sample/jobs/10001"
        a.letter = "I'm applying for the Python Engineer role on your sensor team. I build services that have to keep working when nobody is watching them.\n\nMy own project Tidepool is a job queue on PostgreSQL. It runs jobs on several workers and hands them over when one stops, which is close to what your readings need.\n\nI haven't used Kafka yet. I live in Mysuru, and I'm used to working from home with people in other time zones."
        a.questions = [Question("First name", required: true), Question("Email", required: true), Question("Resume/CV", .file, required: true), Question("Cover letter", .file), Question("What is your notice period?", required: true), Question("Why do you want to work on water networks?", .long, required: true),
                       Question("Have you run a service that people depend on at night?", .choice, options: ["Yes", "No"], required: true), Question("Which hours can you overlap with Oslo?", required: true), Question("How did you hear about us?")]
        a.answers = [plain("Why do you want to work on water networks?"): "The hard part is a service that stays right when readings arrive late or twice. That is what I like working on, and it's what Tidepool is about."]
        a.hints = [plain("Have you run a service that people depend on at night?"): "Your resume says Tidepool ran jobs on several workers, but not who depended on it.", plain("Which hours can you overlap with Oslo?"): "Your resume says you work from home, without hours."]
        a.checks = ["Kafka is nice to have, and isn't on your resumes.", "They ask for three years. Your resume shows two years and three months."]; a.made = Date(); a.pdf = "Asha_Rao_Lumenfjord.pdf"
        return a
    }
    @MainActor static func jobs(_ m: JobsModel, _ state: String) {
        m.isSample = true
        if state == "nojobs" { return }
        m.about = about; m.rules = JobRules(on: true, minimum: 20, maxYears: 5, roles: "Python or data services, remote first. No consulting.", avoid: ["Old Employer"]); m.helperOn = state != "nohelper"
        m.last = .init(searched: Date().addingTimeInterval(-3600), new: 9, read: 20_914, looked: Date()); m.resumeFolder = { "~/work/resumes" }
        let l = [job(1, "Lumenfjord", "Python Engineer, Sensor Data", "Remote, India", 3, 2, "INR 2400000 to 3200000 annual", years: 3), job(2, "Otterwick Labs", "Applied AI Engineer", "Remote, India", 3, 1, "INR 3000000 to 4500000 annual"), job(3, "Brindlemoor", "Backend Engineer, Evaluation", "Pune, India", 2, 1), job(4, "Tarnstone", "Machine Learning Engineer", "Remote, worldwide", 2, 3, "USD 60000 to 80000 annual"),
                 job(5, "Pellucid Maps", "Data Services Engineer", "Remote, India", 3, 4), job(6, "Quandry Foods", "AI Engineer", "Bengaluru", 0, 2, "INR 1000000 to 1400000 annual"), job(7, "Vellichor Press", "Senior Platform Engineer", "Remote, India", 3, 5, years: 8), job(8, "Sundry Kites", "LLM Engineer", "Hyderabad, India", 2, 6),
                 job(9, "Mossgate", "Python Developer", "Remote, India", 3, 9), job(10, "Fennel & Ash", "AI Engineer, Search", "Remote, India", 3, 12), job(11, "Cobblewren", "Founding Engineer", "Remote, India", 3, 13), job(12, "Halcyon Tiles", "Agent Engineer", "Chennai, India", 2, 8)]
        func t(_ s: Stage, _ v: Verdict.Fit, _ why: String, _ watch: String = "") -> Track { var t = Track(); t.stage = s; t.verdict = Verdict(fit: v, why: why, watch: watch); return t }
        var a = t(.open, .good, "You've built what they need: Python services, job queues and PostgreSQL.", "They ask for three years, and you have a little over two."); a.application = application; a.job = l[0]
        var b = t(.applied, .good, "Agents and evaluation in Python, which is your last job."); b.application = application; b.application!.pdf = "Asha_Rao_Mossgate.pdf"; b.job = l[8]; b.applied = Day.today.adding(-8); b.followUp = Day.today.adding(-1); b.changed = b.applied
        var c = t(.applied, .maybe, "Search over notes, like Lantern."); c.application = application; c.job = l[9]; c.applied = Day.today.adding(-2); c.followUp = Day.today.adding(5); c.changed = c.applied
        var d = t(.interview, .good, "The first engineer after the founders, on a queue much like yours."); d.application = application; d.job = l[10]; d.interview = Day.today.adding(4)
        var e = t(.skipped, .maybe, "Agents in Python."); e.job = l[11]; e.changed = .today
        m.tracks = [l[0].id: a, l[8].id: b, l[9].id: c, l[10].id: d, l[11].id: e, l[1].id: t(.open, .good, "Agents with tools and evaluation in Python, close to your last two projects."), l[2].id: t(.open, .good, "Test sets and scoring for models, which you did at your last job.", "Three office days a week in Pune."), l[3].id: t(.open, .maybe, "Python and fine-tuning fit.", "Most of the work is in PyTorch, which isn't on your resume.")]
        m.fill(l)
        switch state {
        case "ready", "jobresume", "jobletter", "jobpost": m.show(l[0].id); m.part = state == "ready" ? "answers" : String(state.dropFirst(3))
        case "applied": m.show(l[8].id)
        case "interview": m.show(l[10].id)
        case "past": m.show(l[11].id)
        case "preparing": m.queue = [l[1].id, l[2].id]; m.startedAt = Date().addingTimeInterval(-38); m.show(l[1].id)
        case "searching": m.work = .search; m.since = Date().addingTimeInterval(-21); m.show(l[1].id)
        case "trouble": m.trouble = "Claude has no usage left"; m.show(.new)
        case "add": m.adds = true; m.show(.new)
        default: m.show(.new)
        }
    }

    static let portfolio = """
    {
      "title": "Projects",
      "items": [
        {
          "icon": "package",
          "title": "Tidepool",
          "kicker": "Queue for Slow Jobs",
          "featured": true,
          "description": "A job queue that keeps going when a worker stops halfway.",
          "points": [
            "Runs jobs on several workers and hands a job over when one of them stops.",
            "Keeps every step in PostgreSQL, so nothing runs twice after a restart."
          ],
          "stack": ["Python", "PostgreSQL", "Redis"],
          "repository": "https://github.com/example/tidepool"
        },
        {
          "icon": "package",
          "title": "Lantern",
          "kicker": "Search for Notes",
          "featured": true,
          "description": "Finds a note by what it is about.",
          "points": [
            "Combines word search and embeddings.",
            "Checks answers against the notes they came from."
          ],
          "stack": ["TypeScript", "SQLite"],
          "repository": "https://github.com/example/lantern"
        }
      ]
    }

    """
    static let resume = """
    \\section{Experience}
    \\resumeSubHeadingListStart
      {Engineer}{Oct 2024 -- Present}
    \\resumeSubHeadingListEnd

    \\section{Projects}
    \\resumeSubHeadingListStart

      % Compass hidden for now; uncomment to restore
    %  \\resumeProjectHeading
    %    {\\textbf{Compass -- Route Planner} $|$ \\href{https://github.com/example/compass}{github.com/example/compass}}{Mar 2026}
    %    \\resumeItemListStart
    %      \\resumeItem{Planned routes.}
    %    \\resumeItemListEnd

      \\resumeProjectHeading
        {\\textbf{Tidepool -- Queue for Slow Jobs} $|$ \\href{https://github.com/example/tidepool}{github.com/example/tidepool}}{May -- Jul 2026}
        \\resumeItemListStart
          \\resumeItem{Ran jobs on several workers and handed them over when one stopped.}
        \\resumeItemListEnd

      \\resumeProjectHeading
        {\\textbf{Harbor -- File Sync} $|$ \\href{https://github.com/example/harbor}{github.com/example/harbor}}{Feb 2026}
        \\resumeItemListStart
          \\resumeItem{Synced files.}
        \\resumeItemListEnd

    \\resumeSubHeadingListEnd

    \\section{Education}
    \\resumeSubHeadingListStart
    \\resumeSubHeadingListEnd

    """
    static let linkedin = """
    # Projects

    ## 1. Tidepool: Queue for Slow Jobs

    - **Dates:** `May 2026 – Jul 2026`

    ```text
    A job queue.
    ```

    ---

    ## 2. Lantern: Search for Notes

    ```text
    Finds a note.
    ```

    <!-- Hidden for now; remove this comment wrapper to restore.

    ## Compass: Route Planner

    -->

    """
    static let github = """
    # Hi, I'm Asha

    ### Experience

    - **Engineer** since Oct 2024 – Present

    ### Selected Projects

    - **[Tidepool](https://github.com/example/tidepool):** A job queue that keeps going.

    ### Skills

    - Python

    """
    static var writeUp: WriteUp {
        var w = WriteUp()
        w.repo = home + "/work/slot-booking"; w.name = "Slot Booking"; w.dates = "Dec 2026"; w.link = "https://github.com/example/slot-booking"; w.kicker = "Interview Scheduling for Courses"
        w.about = "A booking site where instructors pick interview slots and admins see the whole term."; w.points = ["Holds a slot while the form is open, so two people can't book the same one.", "Exports every booking to a sheet for the course office."]
        w.stack = ["Python", "Flask", "PostgreSQL", "Docker"]; w.resumeKicker = "Interview Scheduling"; w.resumePoints = ["Built slot booking with row locks in PostgreSQL, so two people can't take the same slot.", "Added sheet exports and emails for the course office."]
        w.post = "A booking site for course interviews.\n\n• Holds a slot while the form is open.\n• Exports bookings to a sheet.\n• Sends an email for each change."; w.skills = ["Python", "Flask", "PostgreSQL"]; w.line = "Interview scheduling with safe slot booking and sheet exports."
        w.places = ["portfolio", "linkedin", "github", "resume:AI.tex"]; w.instead = ["resume:AI.tex": "Harbor"]
        return w
    }
    static var places: [Place] {
        [("portfolio", "Portfolio", PlaceKind.portfolio, portfolio), ("linkedin", "LinkedIn", .linkedin, linkedin), ("github", "GitHub", .github, github), ("AI.tex", "AI Engineer", .resume, resume), ("Software.tex", "Software Engineer", .resume, resume.replacingOccurrences(of: "Harbor", with: "Lantern"))].map { f, n, k, t in
            var p = Place(kind: k, name: n, path: "/sample/" + f, text: t, projects: Places.projects(t, k)); p.changed = Day("2026-12-01")!.date; p.periods = Places.periods(t); return p
        }
    }
    @MainActor static func profile(_ p: ProfileModel, _ state: String) {
        p.saved.paths = ProfilePaths(portfolio: "~/work/site", resumes: "~/work/resumes", linkedin: "~/work/linkedin", github: "~/work/asha", projects: ["~/work"])
        if state == "noprofile" { p.saved.paths = ProfilePaths(); return }
        p.places = places
        p.allMismatches = [.init(id: "1", title: "Harbor isn't in your portfolio", detail: "It's on your AI Engineer resume", fix: .writeUp("Harbor")), .init(id: "missing|github|lantern", title: "Lantern is missing on GitHub", detail: "It's in your portfolio", fix: .addTo(place: "github", project: "Lantern"))]
        p.allFresh = [("grading-portal", 214, "2026-12-03", "Marks papers with two reviewers and keeps every change"), ("slot-booking", 58, "2026-12-10", "Interview slots for courses"), ("weather-cards", 31, "2026-11-12", "Small cards with the weather of the week")].map { n, c, d, a in .init(path: home + "/work/" + n, name: n, commits: c, first: Day("2026-11-02")!, last: Day(d)!, about: a) }
        if state == "mismatch" { p.pick = .mismatch("missing|github|lantern") }
        if ["draft", "resume", "linkedin", "github"].contains(state) { let w = writeUp; p.saved.drafts = [w]; p.pick = .draft(w.id); p.shownPlace = state == "resume" ? "resume:AI.tex" : state == "draft" ? nil : state }
        if state == "writing" { p.writing[home + "/work/grading-portal"] = Date().addingTimeInterval(-12) }
        if state == "outgoing" {
            var w = writeUp; w.applied = Date(); w.toPaste = true; p.saved.drafts = [w]
            p.publish = [.init(repo: "/sample/site", name: "Portfolio", files: ["src/data/projects.json", "public/resume-ai.pdf"], message: "added slot booking", behind: false, ahead: 0)]
        }
    }
}
