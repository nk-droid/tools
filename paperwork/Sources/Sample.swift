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
        if state == "saved" { v = m.open!; m.edit { $0.saved = .init(at: today.date, file: "~/Documents/Invoices/Northwind Invoice 09.pdf", number: 9, date: v.date, rows: v.rows) } }
        if state == "wrong" { m.addRow("Question Paper Review"); m.savePDF() }
        profile(m.profile, state)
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
