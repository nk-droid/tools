import AppKit

/// Made-up data, for pictures and tests. Nothing in here is a real person or account.
enum Sample {
    static var details: Details {
        var d = Details()
        d.name = "Asha Rao"; d.address = "12 Lake View Road,\nIndiranagar, Mysuru - 570001"; d.phone = "+91 90000 00000"; d.email = "asha@example.com"; d.pan = "ABCDE1234F"
        d.billTo = "Marigold Theatre\nBox Office\n14 Lighthouse Road\nKochi – 682001\nGST: 32ABCDE1234F1Z5"
        d.bank = "A/c Holder Name: Asha Rao\nAccount No: 000011112222\nBank Name: Example Bank\nBranch Name: MYSURU\nIFSC Code: EXMP0000001"
        d.declaration = "GST Declaration: According to section 22 or 24(ii)/(v) of the Central Goods and Services Tax Act, 2017, respectively, I am not liable to obtain registration as a normal taxpayer or a casual/non-resident taxable person."
        d.usualHours = 60; d.folder = "~/Documents/Invoices"; d.file = "Marigold Invoice {number}"; d.workFolders = ["~/work"]
        return d
    }
    static let today = Day("2026-12-18")!
    static func old() -> [Invoice] {
        func v(_ n: Int, _ d: String, _ s: String, _ r: [(String, Double)]) -> Invoice { Invoice(number: n, date: Day(d)!, start: Day(s)!, rows: r.map { Row(name: $0.0, hours: $0.1) }, imported: true) }
        return [v(7, "2026-10-18", "2026-09-18", [("Planning Calls", 8), ("Ticket Shop", 30), ("Stage Rehearsal (x2)", 4), ("Small fixes", 9)]),
                v(8, "2026-11-18", "2026-10-18", [("Planning Calls", 10), ("Ticket Shop", 26.5), ("Stage Rehearsal (x3)", 6), ("Programme Booklet", 5), ("Small fixes", 8)])]
    }
    static var log: WorkLog {
        var l = WorkLog(), p = home + "/work/"
        func add(_ d: String, _ n: String, _ m: Double, _ c: [String]) { l.days[d, default: [:]][p + n] = DayWork(minutes: m, commits: c) }
        add("2026-11-24", "ticket-shop", 190, ["added gift cards", "added a page for returns", "fixed totals with a discount"]); add("2026-11-25", "ticket-shop", 260, ["added a list of sales", "updated the evening page"])
        add("2026-12-03", "ticket-shop", 340, ["added family tickets"]); add("2026-12-09", "seat-map", 280, ["added rows and seats", "added zoom", "added prices by area", "added wheelchair places", "added the view from a seat"])
        add("2026-12-10", "seat-map", 150, ["added a page for the box office"])
        p = ""
        return l
    }
    static var meetings: [Meeting] {
        func m(_ i: Int, _ t: String, _ d: String, _ h: Double) -> Meeting { let s = Day(d)!.date.addingTimeInterval(17 * 3600); return Meeting(id: "m\(i)", title: t, start: s, end: s.addingTimeInterval(h * 3600)) }
        return [m(1, "Planning Calls", "2026-11-20", 1), m(2, "Planning Calls", "2026-11-27", 1.5), m(3, "Planning Calls", "2026-12-04", 1), m(4, "Planning Calls", "2026-12-11", 1.5), m(5, "Stage Rehearsal", "2026-11-28", 2), m(6, "Stage Rehearsal", "2026-12-12", 2)]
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
        m.details = details; m.signature = signature; m.invoices = old(); m.log = log; m.meetings = meetings; m.calendarOn = state != "calendar"; m.names = [home + "/work/ticket-shop": "Ticket Shop"]
        if state == "empty" { m.invoices = []; m.details = Details(); m.openID = nil; return }
        var v = Invoice(number: 9, date: today, start: Day("2026-11-18")!)
        m.invoices.append(v); m.openID = v.id; m.refresh()
        if state != "new" {
            for f in m.finds.prefix(2) { m.add(f) }
            m.addRow("Small fixes"); m.edit { $0.rows[$0.rows.count - 1].hours = 7 }
        }
        // Two of the older ones as if they were made here, one of them late.
        if ["unpaid", "late", "remind", "reminded"].contains(state) {
            for (i, ago) in [(0, 41), (1, 12)] { let o = m.invoices[i], s = Day.today.adding(-ago); m.invoices[i].imported = false; m.invoices[i].saved = .init(at: s.date, file: "~/Documents/Invoices/Marigold Invoice \(padded(o.number)).pdf", number: o.number, date: o.date, rows: o.rows); m.invoices[i].sent = s }
            if state == "late" { m.openID = m.invoices[0].id }; if state.hasPrefix("remind") { m.remind(on: Int(Day.today.adding(state == "remind" ? 4 : -1).text.suffix(2)), at: 10 * 60); m.details.remindSince = .distantPast }; m.refresh()
        }
        if state == "old" { m.openID = m.invoices[1].id; m.refresh() }
        if state == "opened" { m.openedFind = m.finds.first?.id }
        if state == "many" { m.edit { v in v.rows += (1...16).map { Row(name: "Another piece of work that was done, number \($0)", hours: Double($0)) } } }
        if ["saved", "sync", "sent", "resend", "paid"].contains(state) { v = m.open!; m.edit { $0.saved = .init(at: today.date, file: "~/Documents/Invoices/Marigold Invoice 09.pdf", number: 9, date: v.date, rows: v.rows) } }
        if ["sent", "resend", "paid"].contains(state) { m.edit { $0.sent = v.date; if state == "paid" { $0.paid = Day.today.adding(-1) } }; if state == "resend" { m.edit { $0.rows[0].hours = 15 } }; m.refresh() }
        if state == "sync" { m.log.days["2026-12-15"] = [home + "/work/ticket-shop": DayWork(minutes: 95, commits: ["added a waiting list", "fixed the list of sales"])]; m.log.days["2026-12-16"] = [home + "/work/seat-map": DayWork(minutes: 130, commits: ["added a page for groups"])]; m.refresh() }
        if state == "wrong" { m.addRow("Programme Booklet"); m.savePDF() }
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
    Lumenfjord makes maps for people who cycle to work. We are 40 people in six countries, and all of us work from home.
    # What you'll do
    • Build the map that 200,000 cyclists open every morning
    • Keep it quick on old phones and slow networks
    • Own what you build, from the first sketch to the last fix
    # What we look for
    • Three years or more with TypeScript in production
    • Experience with maps, canvas or other graphics
    • Clear writing, because most of our decisions are written down
    # Nice to have
    • Svelte, or another small framework
    # What we offer
    • A budget for your desk, and 30 days off
    # Equal opportunity
    We hire people of every background.
    """
    static func job(_ n: Int, _ company: String, _ title: String, _ place: String, _ rank: Int, _ days: Int, _ pay: String = "", years: Int? = nil) -> Job { Job(id: "greenhouse:sample:\(n)", company: company, title: title, url: "https://job-boards.greenhouse.io/sample/jobs/\(10_000 + n)", place: place, rank: rank, pay: pay, posted: Day.today.adding(-days), years: years, text: post) }
    static var application: Application {
        var a = Application(); a.base = "Frontend Engineer"; a.headline = ["Frontend Engineer", "Maps and Canvas", "Accessible Design"]
        a.summary = "Frontend engineer with two years of TypeScript in production, from shop pages to interactive maps. Built a trail map that works without a signal."
        a.projects = ["Fernway", "Crumb"]; a.lead = []; a.skills = []; a.form = "https://job-boards.greenhouse.io/sample/jobs/10001"
        a.letter = "I'm applying for the Frontend Engineer role on your maps team. I build pages that stay quick on an old phone.\n\nMy own project Fernway is a trail map that works without a signal. It keeps a whole valley on the phone and draws the paths on a canvas, which is close to what your riders need.\n\nI haven't used Svelte yet. I live in Mysuru, and I'm used to working from home with people in other time zones."
        a.questions = [Question("First name", required: true), Question("Email", required: true), Question("Resume/CV", .file, required: true), Question("Cover letter", .file), Question("What is your notice period?", required: true), Question("Why do you want to make maps for cyclists?", .long, required: true),
                       Question("Have you made a map that people use outdoors?", .choice, options: ["Yes", "No"], required: true), Question("Which hours can you overlap with Oslo?", required: true), Question("How did you hear about us?")]
        a.answers = [plain("Why do you want to make maps for cyclists?"): "The hard part is a map you can read in the rain, in two seconds. That is what I like working on, and it's what Fernway is about."]
        a.hints = [plain("Have you made a map that people use outdoors?"): "Your resume says Fernway works without a signal, but not who uses it.", plain("Which hours can you overlap with Oslo?"): "Your resume says you work from home, without hours."]
        a.checks = ["Svelte is nice to have, and isn't on your resumes.", "They ask for three years. Your resume shows two years and three months."]; a.made = Date(); a.pdf = "Asha_Rao_Lumenfjord.pdf"
        return a
    }
    @MainActor static func jobs(_ m: JobsModel, _ state: String) {
        m.isSample = true
        if state == "nojobs" { return }
        m.about = about; m.rules = JobRules(on: true, minimum: 20, maxYears: 5, roles: "Frontend or map work, remote first. No agencies.", avoid: ["Old Employer"]); m.rules.tiers = ["lumenfjord": 1, "otterwick": 2, "pellucidmaps": 1, "mossgate": 2, "fennelash": 1]; m.helperOn = state != "nohelper"
        m.last = .init(searched: Date().addingTimeInterval(-3600), new: 9, read: 20_914); m.resumeFolder = { "~/work/resumes" }
        let l = [job(1, "Lumenfjord", "Frontend Engineer, Maps", "Remote, India", 3, 2, "INR 2400000 to 3200000 annual", years: 3), job(2, "Otterwick Labs", "Design Systems Engineer", "Remote, India", 3, 1, "INR 3000000 to 4500000 annual"), job(3, "Brindlemoor", "Web Engineer, Accessibility", "Pune, India", 2, 1), job(4, "Tarnstone", "Mobile Engineer", "Remote, worldwide", 2, 3, "USD 60000 to 80000 annual"),
                 job(5, "Pellucid Maps", "Map Tools Engineer", "Remote, India", 3, 4), job(6, "Quandry Foods", "Web Developer", "Bengaluru", 0, 2, "INR 1000000 to 1400000 annual"), job(7, "Vellichor Press", "Senior Frontend Engineer", "Remote, India", 3, 5, years: 8), job(8, "Sundry Kites", "Creative Developer", "Hyderabad, India", 2, 6),
                 job(9, "Mossgate", "Frontend Developer", "Remote, India", 3, 9), job(10, "Fennel & Ash", "Web Engineer, Shop", "Remote, India", 3, 12), job(11, "Cobblewren", "Product Engineer", "Remote, India", 3, 13), job(12, "Halcyon Tiles", "UI Engineer", "Chennai, India", 2, 8)]
        func t(_ s: Stage, _ v: Verdict.Fit, _ why: String, _ watch: String = "") -> Track { var t = Track(); t.stage = s; t.verdict = Verdict(fit: v, why: why, watch: watch); return t }
        var a = t(.open, .good, "You've built what they need: maps, canvas and TypeScript.", "They ask for three years, and you have a little over two."); a.application = application; a.job = l[0]
        var b = t(.applied, .good, "Shop pages in TypeScript, which is your last job."); b.application = application; b.application!.pdf = "Asha_Rao_Mossgate.pdf"; b.job = l[8]; b.applied = Day.today.adding(-8); b.followUp = Day.today.adding(-1); b.changed = b.applied
        var c = t(.applied, .maybe, "A shop with many pictures, like Birdbook."); c.application = application; c.job = l[9]; c.applied = Day.today.adding(-2); c.followUp = Day.today.adding(5); c.changed = c.applied
        var d = t(.interview, .good, "The first engineer after the founders, on a map much like yours."); d.application = application; d.job = l[10]; d.interview = Day.today.adding(4)
        var e = t(.skipped, .maybe, "Small tools in TypeScript."); e.job = l[11]; e.changed = .today
        m.tracks = [l[0].id: a, l[8].id: b, l[9].id: c, l[10].id: d, l[11].id: e, l[1].id: t(.open, .good, "Shared buttons, forms and colours, close to your last two projects."), l[2].id: t(.open, .good, "Keyboard and screen reader work, which you did at your last job.", "Three office days a week in Pune."), l[3].id: t(.open, .maybe, "TypeScript and offline work fit.", "Most of the work is in Kotlin, which isn't on your resume.")]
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
        case "sorted": m.show(.new); m.order = .pay
        case "tiers": m.show(.new); m.order = .tier; m.only = 2
        case "recent": m.show(.new); m.within = 1
        case "recentnone": m.show(.new); m.only = 1; m.within = 1
        case "recentlong": m.show(.new); m.order = .years; m.only = 2; m.within = 1
        case "sortedyears": m.show(.new); m.order = .years
        default: m.show(.new)
        }
    }

    static let portfolio = """
    {
      "title": "Projects",
      "items": [
        {
          "icon": "package",
          "title": "Fernway",
          "kicker": "Trail Maps Offline",
          "featured": true,
          "description": "A trail map that still works when the phone has no signal.",
          "points": [
            "Keeps the map of a whole valley on the phone.",
            "Draws the paths on a canvas, so it stays quick on old phones."
          ],
          "stack": ["TypeScript", "Canvas", "SQLite"],
          "repository": "https://github.com/example/fernway"
        },
        {
          "icon": "package",
          "title": "Birdbook",
          "kicker": "Sightings for Birdwatchers",
          "featured": true,
          "description": "Writes down which bird you saw, and where.",
          "points": [
            "Finds a bird by its colours and size.",
            "Works with one hand, for cold mornings."
          ],
          "stack": ["TypeScript", "CSS"],
          "repository": "https://github.com/example/birdbook"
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

      % Kiteday hidden for now; uncomment to restore
    %  \\resumeProjectHeading
    %    {\\textbf{Kiteday -- Wind for Kite Flyers} $|$ \\href{https://github.com/example/kiteday}{github.com/example/kiteday}}{Mar 2026}
    %    \\resumeItemListStart
    %      \\resumeItem{Showed the wind.}
    %    \\resumeItemListEnd

      \\resumeProjectHeading
        {\\textbf{Fernway -- Trail Maps Offline} $|$ \\href{https://github.com/example/fernway}{github.com/example/fernway}}{May -- Jul 2026}
        \\resumeItemListStart
          \\resumeItem{Kept the map of a whole valley on the phone.}
        \\resumeItemListEnd

      \\resumeProjectHeading
        {\\textbf{Crumb -- Recipe Scaling} $|$ \\href{https://github.com/example/crumb}{github.com/example/crumb}}{Feb 2026}
        \\resumeItemListStart
          \\resumeItem{Scaled recipes.}
        \\resumeItemListEnd

    \\resumeSubHeadingListEnd

    \\section{Education}
    \\resumeSubHeadingListStart
    \\resumeSubHeadingListEnd

    """
    static func has(_ p: Place) -> Bool { p.path.hasPrefix("/sample/") }
    /// The whole page around the made-up resume, with a job and a degree in it.
    static func paper(_ t: String) -> String {
        #"""
        \documentclass[a4paper,11pt]{article}
        \usepackage[margin=0.7in]{geometry}
        \usepackage{enumitem}
        \usepackage[hidelinks]{hyperref}
        \pagestyle{empty}
        \setlength{\parindent}{0pt}
        \renewcommand{\section}[1]{\par\vspace{9pt}{\large\textbf{\MakeUppercase{#1}}}\par\vspace{-8pt}\rule{\textwidth}{0.4pt}\par}
        \newcommand{\job}[4]{\item \textbf{#1} \hfill #2 \\ \textit{#3} \hfill \textit{#4}}
        \newcommand{\resumeItem}[1]{\item{#1}}
        \newcommand{\resumeProjectHeading}[2]{\item {#1} \hfill \textit{#2}}
        \newcommand{\resumeSubHeadingListStart}{\begin{itemize}[leftmargin=0in, label={}, topsep=0pt, itemsep=4pt]}
        \newcommand{\resumeSubHeadingListEnd}{\end{itemize}}
        \newcommand{\resumeItemListStart}{\begin{itemize}[leftmargin=14pt, label=\textbullet, topsep=1pt, itemsep=0pt]}
        \newcommand{\resumeItemListEnd}{\end{itemize}}
        \begin{document}
        \begin{center}{\LARGE \textbf{ASHA RAO}} \\[4pt] {\small Frontend Engineer $|$ Maps and Canvas $|$ Accessible Design} \\[2pt] {\small Mysuru, India $|$ asha@example.com $|$ github.com/example}\end{center}
        \section{Skills}
        \textbf{Languages:} TypeScript, JavaScript, HTML, CSS \\ \textbf{Drawing:} Canvas, SVG, map tiles \\ \textbf{Also:} Screen readers, keyboard use, slow networks

        """# + "\n" + t.replacingOccurrences(of: "  {Engineer}{Oct 2024 -- Present}", with: #"\job{Fernbank Studio}{Mysuru, India}{Engineer}{Oct 2024 -- Present}"# + "\n" + #"\resumeItemListStart\resumeItem{Built shop pages that stay quick on an old phone.}\resumeItem{Made every form work with a keyboard and a screen reader.}\resumeItemListEnd"#)
            .replacingOccurrences(of: #"(\\section\{Education\}\s*\\resumeSubHeadingListStart)"#, with: "$1\n\\\\job{Lakeside College of Design}{Mysuru, India}{Interaction Design}{2020 -- 2024}", options: .regularExpression) + "\n\\end{document}\n"
    }
    @MainActor private static var papers: [String: Data] = [:]
    @MainActor static func pdf(_ t: String) -> Data? { if let d = papers[t] { return d }; if case .success(let d) = Resume.build(paper(t), name: "a.tex") { papers[t] = d; return d }; return nil }
    static func leaves(_ p: Place) -> [Places.Leaf] {
        guard p.kind == .linkedin else { return [.init(path: p.path, text: p.text)] }
        return [.init(path: "/sample/01-headline-and-intro.md", text: "# Headline\n\n> **42 of 220 characters**\n\n```text\nFrontend Engineer, maps that work offline\n```\n\n| Field | Value |\n|---|---|\n| **Name** | `Asha Rao` |\n| **Place** | `Mysuru, India` *(or remote)* |\n"), .init(path: "/sample/02-about.md", text: "# About\n\nI make pages that stay quick on an old phone."), .init(path: p.path, text: p.text)]
    }
    static let linkedin = """
    # Projects

    ## 1. Fernway: Trail Maps Offline

    - **Dates:** `May 2026 – Jul 2026`

    ```text
    A trail map.
    ```

    ---

    ## 2. Birdbook: Sightings for Birdwatchers

    ```text
    Writes down birds.
    ```

    <!-- Hidden for now; remove this comment wrapper to restore.

    ## Kiteday: Wind for Kite Flyers

    -->

    """
    static let github = """
    # Hi, I'm Asha

    ### Experience

    - **Engineer** since Oct 2024 – Present

    ### Selected Projects

    - **[Fernway](https://github.com/example/fernway):** A trail map that works without a signal.

    ### Skills

    - TypeScript

    """
    static var writeUp: WriteUp {
        var w = WriteUp()
        w.repo = home + "/work/seat-map"; w.name = "Seat Map"; w.dates = "Dec 2026"; w.link = "https://github.com/example/seat-map"; w.kicker = "Seats for Small Theatres"
        w.about = "A seat picker for small theatres, with prices by area."; w.points = ["Shows the stage as you would see it from each seat.", "Shows which places have space for a wheelchair."]
        w.stack = ["TypeScript", "SVG", "Node.js"]; w.resumeKicker = "Seats for Theatres"; w.resumePoints = ["Drew a seat map in SVG that shows the stage from each seat.", "Added wheelchair places and prices by area."]
        w.post = "A seat picker for small theatres.\n\n• Shows the stage from each seat.\n• Shows wheelchair places.\n• Has prices by area."; w.skills = ["TypeScript", "SVG", "Node.js"]; w.line = "Seat picking for small theatres, with prices by area."
        w.places = ["portfolio", "linkedin", "github", "resume:Frontend.tex"]; w.instead = ["resume:Frontend.tex": "Crumb"]
        return w
    }
    static var update: WriteUp {
        var w = WriteUp()
        w.repo = home + "/work/fernway"; w.name = "Fernway"; w.kicker = "Trail Maps and Routes Offline"; w.about = "A trail map that plans a walk and works when the phone has no signal."
        w.points = ["Plans routes that avoid steep paths, from the map that is on the phone.", "Shares a walk with a friend, and shows the weather in the valley."]; w.stack = ["TypeScript", "Canvas", "SQLite", "WebRTC"]; w.skills = ["TypeScript", "Canvas", "SQLite"]
        w.post = "A trail map that plans a walk without a signal.\n\n• Finds routes that avoid steep paths.\n• Shares a walk with a friend nearby.\n• Keeps a whole valley on the phone."; w.line = "A trail map that plans routes and works without a signal."
        func words(_ k: String, _ p: [String], _ d: String) -> WriteUp.Words { .init(kicker: k, points: p, dates: d) }
        w.update = .init(since: Day("2026-08-02")!, at: today.date, commits: 96, news: ["routes that avoid steep paths", "sharing a walk", "weather", "a compass"], words: [
            "resume:Frontend.tex": words("Trail Maps Offline", ["Planned routes that avoid steep paths on a **map of a whole valley** kept on the phone."], "May – Dec 2026"),
            "resume:Maps.tex": words("Maps and Routes Offline", ["Found routes that avoid steep paths, without a signal."], "May – Dec 2026"), "linkedin": words("", [], "May 2026 – Dec 2026")])
        w.places = ["portfolio", "linkedin", "github", "resume:Frontend.tex", "resume:Maps.tex"]
        return w
    }
    static var places: [Place] {
        [("projects.json", "Portfolio", PlaceKind.portfolio, portfolio), ("05-projects.md", "LinkedIn", .linkedin, linkedin), ("README.md", "GitHub", .github, github), ("Frontend.tex", "Frontend Engineer", .resume, resume), ("Maps.tex", "Map Engineer", .resume, resume.replacingOccurrences(of: "Crumb", with: "Birdbook"))].map { f, n, k, t in
            var p = Place(kind: k, name: n, path: "/sample/" + f, text: t, projects: Places.projects(t, k)); p.changed = Day("2026-12-01")!.date; p.periods = Places.periods(t); return p
        }
    }
    @MainActor static func profile(_ p: ProfileModel, _ state: String) {
        p.saved.paths = ProfilePaths(portfolio: "~/work/site", resumes: "~/work/resumes", linkedin: "~/work/linkedin", github: "~/work/asha", projects: ["~/work"])
        if state == "noprofile" { p.saved.paths = ProfilePaths(); return }
        p.places = places
        p.allMismatches = [.init(id: "1", title: "Crumb isn't in your portfolio", detail: "It's on your Frontend Engineer resume", fix: .writeUp("Crumb")), .init(id: "missing|github|birdbook", title: "Birdbook is missing on GitHub", detail: "It's in your portfolio", fix: .addTo(place: "github", project: "Birdbook"))]
        p.allFresh = [("ticket-shop", 214, "2026-12-03", "Sells tickets for a small theatre, with family prices"), ("seat-map", 58, "2026-12-10", "Pick a seat in a small theatre"), ("tea-timer", 31, "2026-11-12", "Tells you when the tea is ready")].map { n, c, d, a in .init(path: home + "/work/" + n, name: n, commits: c, first: Day("2026-11-02")!, last: Day(d)!, about: a) }
        p.allOutdated = [.init(repo: .init(path: home + "/work/fernway", name: "Fernway", commits: 302, first: Day("2026-05-04")!, last: Day("2026-12-16")!, about: ""), name: "Fernway", since: Day("2026-08-02")!.date, commits: 96, added: ["added routes that avoid steep paths", "added sharing a walk with a friend", "added weather for the whole valley", "added a compass", "added huts and springs", "added walks that others made"])]
        if state.hasPrefix("update") { let w = update; p.saved.drafts = [w]; p.pick = .draft(w.id); p.shownPlace = state == "updateresume" ? "resume:Frontend.tex" : state == "updatelinkedin" ? "linkedin" : nil }
        if state.hasPrefix("see") {
            let w = update, id = ["seeresume": "resume:Frontend.tex", "seelinkedin": "linkedin", "seegithub": "github"][state.components(separatedBy: "-")[0]] ?? "github"
            if !state.hasSuffix("-now") { p.saved.drafts = [w]; p.pick = .draft(w.id); p.shownPlace = id }
            p.preview = id
        }
        if state == "mismatch" { p.pick = .mismatch("missing|github|birdbook") }
        if ["draft", "resume", "linkedin", "github"].contains(state) { let w = writeUp; p.saved.drafts = [w]; p.pick = .draft(w.id); p.shownPlace = state == "resume" ? "resume:Frontend.tex" : state == "draft" ? nil : state }
        if state.hasPrefix("remove") {
            p.removeFrom = ["portfolio", "linkedin", "resume:Frontend.tex"]; p.shownPlace = state == "removelinkedin" ? "linkedin" : nil; p.pick = state == "removed" ? .removed("Fernway") : .remove("Fernway")
            p.reach = .init(repos: ["/sample/site": "Portfolio"], mentions: ["caseStudies.js", "sitemap.xml"].map { "/sample/site/" + $0 } + ["/sample/linkedin/03-featured.md"])
            if state == "removed" { p.places = p.places.map { x in var x = x; if p.removeFrom.contains(x.id), let t = Remove.new("Fernway", x) { x.text = t; x.projects = Places.projects(t, x.kind) }; return x }; p.saved.gone = ["Fernway"] }
        }
        if state == "writing" { p.writing[home + "/work/ticket-shop"] = Date().addingTimeInterval(-12) }
        if state == "outgoing" {
            var w = writeUp; w.applied = Date(); w.toPaste = true; p.saved.drafts = [w]
            p.publish = [.init(repo: "/sample/site", name: "Portfolio", files: ["src/data/projects.json", "public/resume-frontend.pdf"], message: "added seat map", behind: false, ahead: 0)]
        }
    }
}
