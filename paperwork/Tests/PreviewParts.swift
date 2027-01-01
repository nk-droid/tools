import AppKit
import PDFKit
import SwiftUI

private final class Calls: @unchecked Sendable {
    private let lock = NSLock(); private var l: [String] = []
    func add(_ s: String) { lock.withLock { l.append(s) } }
    var all: [String] { lock.withLock { l } }
}

extension Parts {
    /// How a resume, LinkedIn and GitHub look, now and with a change.
    static func preview() {
        markdown(); maker(); papers(); changes(); previewWindow()
    }

    private static func markdown() {
        func kinds(_ s: String) -> [Markdown.Kind] { Markdown.blocks(s).map(\.kind) }
        equal(kinds("# A #\n\nOne\ntwo  \nthree\n\nFour\n"), [.heading(1, "A"), .text("One two\nthree"), .text("Four")], "Headings and texts")
        equal(kinds("A\n===\nB\n---\nC\n\n---\n* * *"), [.heading(1, "A"), .heading(2, "B"), .text("C"), .line, .line], "Underlined headings, and lines")
        equal(kinds("- a\n  - b\n    more\n- c\n1. d\n2) e\n- [x] f\n- [ ] g"), [.item(0, "•", "a"), .item(1, "•", "b more"), .item(0, "•", "c"), .item(0, "1.", "d"), .item(0, "2)", "e"), .item(0, "•", "☑ f"), .item(0, "•", "☐ g")], "Lists in lists")
        equal(kinds("- a\n\n  ```text\n  x <b>\n    # y\n  ```\n\n```\nopen"), [.item(0, "•", "a"), .code("x <b>\n  # y"), .code("open")], "Text in a fence stays as it is, also without an end")
        equal(kinds("| A | B |\n|:--|--:|\n| **1** | x \\| y |\nafter"), [.table([["A", "B"], ["**1**", "x | y"]]), .text("after")], "A table")
        equal(kinds("> one\n> two\n\nthree"), [.quote("one two"), .text("three")], "A quote")
        equal(kinds("a <!-- no\n\n# Hidden\n--> b"), [.text("a  b")], "Comments aren't shown"); check(!kinds(Sample.linkedin).contains { "\($0)".contains("Kiteday") }, "Nor a project in one")
        let top = Markdown.blocks("<div align=\"center\">\n\n# Hi\n\n<a href=\"https://x.example\"><img src=\"https://img.shields.io/badge/A-B-blue\" alt=\"A\"></a>\n![C](c.png)\n\n</div>\n\n<h3>Left <b>one</b></h3>\nAfter<br>it `<i>`")
        equal(top, [.init(kind: .heading(1, "Hi"), centered: true), .init(kind: .pictures([.init(name: "A", source: "https://img.shields.io/badge/A-B-blue", link: "https://x.example"), .init(name: "C", source: "c.png")]), centered: true), .init(kind: .heading(3, "Left **one**")), .init(kind: .text("After\nit `<i>`"))], "The HTML of a README")
        equal(kinds("See ![a map](m.png) here"), [.text("See a map here")], "A picture in a text is its name"); equal(kinds(""), [], "Nothing")
        equal(Markdown.badge("https://img.shields.io/badge/My__Site-a%20b--c-0A66C2?style=flat"), .init(label: "My_Site", text: "a b-c", color: "0a66c2"), "A badge"); equal(Markdown.badge("https://img.shields.io/badge/Email-red"), .init(label: "", text: "Email", color: "e05d44"), "With one part"); equal(Markdown.badge("https://img.shields.io/badge/a-b-nonsense")?.color, "9f9f9f", "A colour nobody knows"); equal(Markdown.badge("https://elsewhere.example/badge/a-b-red"), nil, "Only theirs")
        let a = Markdown.blocks("# A\n\none\n\n---\n\ntwo"), b = Markdown.blocks("# A\n\none\n\n---\n\nnew\n\n---\n\ntwo changed"); equal(Markdown.new(b, than: a), [3, 5], "What is new, without the lines between"); equal(Markdown.new(a, than: a), [], "Nothing is")
        let s = MarkdownView.styled("**b** [x](media/a.gif) `c`", "/sample", 13); equal(s.runs.compactMap(\.link).map(\.path), ["/sample/media/a.gif"], "A link starts at the folder of its file"); equal(String(s.characters), "b x c", "Without the signs")
    }

    private static func maker() {
        let calls = Calls(), m = PaperMaker(), build: @Sendable (String) -> Result<Data, Resume.Problem> = { calls.add($0); Thread.sleep(forTimeInterval: 0.15); return $0 == "bad" ? .failure(.init(text: "Line 3 is wrong")) : .success(Data($0.utf8)) }
        func said() -> String? { m.data.map { String(decoding: $0, as: UTF8.self) } }
        m.make("a", of: "x", build: build); check(m.isBusy && m.data == nil, "Makes a page"); check(wait(5) { said() == "a" } && !m.isBusy, "Made it")
        for t in ["ab", "abc", "abcd"] { m.make(t, of: "x", build: build); _ = wait(0.05) { false } }; equal(said(), "a", "The old page stays while someone types"); check(wait(5) { said() == "abcd" }, "Then the newest"); equal(calls.all, ["a", "abcd"], "Nothing in between is made")
        m.make("bad", of: "x", build: build); check(wait(5) { m.problem == "Line 3 is wrong" } && said() == "abcd", "Says what is wrong, and keeps the page"); m.make("a", of: "x", build: build); check(said() == "a" && m.problem.isEmpty && calls.all.count == 3, "One that was made is there at once")
        m.make("one", of: "y", build: build); equal(said(), nil, "Never the page of another resume"); _ = wait(0.05) { false }; m.make("two", of: "z", build: build); var seen: Set<String?> = []; check(wait(5) { seen.insert(said()); return said() == "two" } && !seen.contains("one"), "Nor one that came too late")
        m.make("three", of: "z", build: build); _ = wait(0.7) { false }; m.show(Data("old".utf8), of: "z"); _ = wait(0.4) { false }; check(said() == "old" && !m.isBusy, "Before stays before")
    }

    private static func papers() {
        check(!PaperPages.shows(0.2...0.3, page: 1, height: 800, in: 700, pair: false) && PaperPages.shows(0.2...0.3, page: 1, height: 800, in: 700, pair: true), "The second page is in view when it's next to the first"); check(PaperPages.shows(0.2...0.3, page: 0, height: 800, in: 700, pair: false) && !PaperPages.shows(0.8...0.95, page: 0, height: 800, in: 700, pair: false), "The top of a page is, and the end isn't")
        guard Tool.path("tectonic") != nil else { return print("skip  tectonic isn't installed") }
        let p = ProfileModel(); Sample.profile(p, "seeresume"); let place = p.previewed!, new = p.proposed(place) ?? ""
        guard let old = p.pdf(place), case .success(let d) = p.builder(place)(new) else { return check(false, "Builds both") }
        let l = Resume.newLines(d, than: old); check(l.count == 1 && l[0]?.count == 1 && l[0]![0].lowerBound > 0.15 && l[0]![0].upperBound < 0.5, "Marks what is new on the page: \(l)"); equal(Resume.newLines(old, than: old).count, 0, "Nothing when it's the same"); equal(Resume.newLines(d, than: nil).count, 0, "Nor without an old one")
        let long = Sample.resume + (0..<70).map { "Line \($0)\\par\n" }.joined(); if case .success(let d) = p.builder(place)(long) { equal(Resume.pages(d), 2, "A longer one has 2 pages"); check(Resume.newLines(d, than: old)[1]?.isEmpty == false, "With marks on both") } else { check(false, "Builds a long one") }
        if case .failure(let e) = p.builder(place)("\\nope") { check(!e.text.isEmpty, "Says what is wrong") } else { check(false, "Nonsense can't be built") }
    }

    private static func changes() {
        // The files of a real folder.
        let dir = tmp + "/li"; for (n, t) in [("05-projects.md", "old"), ("01-headline-and-intro.md", "# Hi"), ("README.md", "x"), (".hidden.md", "x"), ("notes.txt", "x")] { write(dir + "/" + n, t) }
        var li = Place(kind: .linkedin, name: "LinkedIn", path: dir + "/05-projects.md", text: "read before", projects: []); let l = Places.leaves(li); equal(l.map(\.name), ["Headline and intro", "Projects", "README"], "The parts of LinkedIn by their names"); equal(l.map(\.text), ["# Hi", "read before", "x"], "The projects as they were read"); li.path = tmp + "/nowhere/a.md"; equal(Places.leaves(li).map(\.text), ["read before"], "At least that one")
        write(dir + "/Maps.pdf", "pdf"); equal(ProfileModel().pdf(Place(kind: .resume, name: "Maps", path: dir + "/Maps.tex", text: "", projects: [])), Data("pdf".utf8), "The PDF next to a resume")
        // Following what is open on the right.
        let p = ProfileModel(); func place(_ id: String) -> Place { p.places.first { $0.id == id }! }
        Sample.profile(p, "update"); p.shownPlace = "github"; equal(p.preview, nil, "Nothing opens by itself"); p.preview = "github"; p.shownPlace = "linkedin"; equal(p.preview, "linkedin", "Follows the place that is chosen"); p.shownPlace = "portfolio"; equal(p.previewed?.id, "linkedin", "A site has no preview"); p.preview = "portfolio"; equal(p.previewed?.id, nil, "Never"); p.preview = "gone"; equal(p.previewed?.id, nil, "Nor a place that isn't there any more")
        check(p.proposed(place("linkedin"))?.contains("Finds routes that avoid steep paths") == true && p.proposed(place("resume:Maps.tex"))?.contains("Found routes") == true, "Shows the new words"); p.saved.drafts[0].places.remove("github"); equal(p.proposed(place("github")), nil, "Not where they don't go"); equal(place("linkedin").text, Sample.linkedin, "Nothing is changed by looking")
        p.showsBefore = true; p.pick = .mismatch("missing|github|birdbook"); equal(p.showsBefore, false, "Another change starts with what is new"); check(p.proposed(place("github"))?.contains("Birdbook") == true && p.proposed(place("linkedin")) == nil, "A project that is added")
        Sample.profile(p, "remove"); check(p.proposed(place("linkedin"))?.contains("Fernway") == false, "One that is removed"); equal(p.proposed(place("github")), nil, "Only where it is"); p.pick = nil; equal(p.proposed(place("linkedin")), nil, "Nothing is open")
        // What a link in a text may start.
        for (n, ok) in [("a.PNG", true), ("a.svg", true), ("a.gif", true), ("a.mp4", true), ("a.pdf", true), ("a.md", true), ("a.tex", true), ("a.command", false), ("a.app", false), ("a.sh", false), ("a.html", false), ("a.webloc", false), ("a.scpt", false), ("a.pkg", false), ("a", false)] { equal(ProfileModel.opens(URL(fileURLWithPath: "/x/" + n)), ok, n + (ok ? " opens" : " is only shown in the Finder")) }
    }

    private static func previewWindow() {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory); NSApp.appearance = NSAppearance(named: .darkAqua)
        let m = Model(); Sample.fill(m, ""); m.tab = .profile; Sample.profile(m.profile, ""); let p = m.profile, h = Hand(m); h.spin(0.6)
        h.click(506, 369); equal(p.preview, "linkedin", "A click on the name of a place shows it"); h.click(371, 42); equal(p.preview, "github", "Another one"); h.click(210, 42); equal(p.preview, nil, "And back"); h.click(742, 335); equal(p.preview, "resume:Frontend.tex", "The link starts with a resume"); h.click(210, 42)
        var copied = ""; p.keep = { copied = $0 }; p.preview = "linkedin"; h.spin(); h.click(1169, 266); equal(copied, "A trail map.", "Copied the text for LinkedIn"); h.click(265, 81); h.spin(); h.click(1169, 250); p.preview = nil; h.spin()
        Sample.profile(p, "updatelinkedin"); h.spin(); h.click(1173, 32); equal(p.preview, "linkedin", "Next to a change, it shows the place of that change"); h.click(642, 42); equal(p.showsBefore, true, "Before"); h.click(716, 42); equal(p.showsBefore, false, "And after"); h.click(1031, 108); equal(p.preview, "github", "Goes along with the places on the right"); h.click(1159, 32); equal(p.preview, nil, "Hid it"); check(p.pick != nil, "The change is still open")
        p.shownPlace = "portfolio"; h.spin(); h.click(1173, 32); check(p.preview == "linkedin" && p.shownPlace == "linkedin", "From the portfolio it goes to the first place it can show")
    }
}
