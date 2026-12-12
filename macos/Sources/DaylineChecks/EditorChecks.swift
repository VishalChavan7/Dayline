import AppKit
import DaylineCore
import DaylineEditor

/// Checks for the Mac note editor, run without a window: HTML round trips (including what the phone writes),
/// text colours in both themes, paste, every formatting command, undo, and a random command fuzz.
@MainActor
func runEditorChecks() {
    let light = NoteStyle(dark: false), dark = NoteStyle(dark: true)
    func roundTrip(_ html: String) -> String { NoteHTML.html(from: NoteHTML.attributed(from: html, style: light)) }
    func rt(_ input: String, _ expected: String? = nil, _ what: String, line: Int = #line) {
        let out = roundTrip(input)
        eq(out, expected ?? input, "editor round trip: \(what)", line: line)
        eq(roundTrip(out), out, "editor round trip is stable: \(what)", line: line)
    }

    // MARK: HTML in and out (the phone's exact output must come back unchanged)
    rt("<p>Hello <b>bold</b> <i>it</i> <u>u</u> <s>s</s></p>", nil, "inline styles")
    rt("<p><span style=\"color: rgba(217, 48, 37, 1.0);\">red</span></p>", nil, "phone text colour")
    rt("<p><span style=\"color: rgba(31, 31, 31, 1.0); background: rgba(255, 245, 157, 1.0);\">hi</span></p>", nil, "phone highlight")
    rt("<p><span style=\"font-size: 21.0px;\"><b>Two</b></span></p>", nil, "phone heading 2")
    rt("<p><span style=\"font-size: 26.0px;\"><b>One</b></span></p>", nil, "phone heading 1")
    rt("<p><span style=\"font-size: 18.0px; font-weight: 600;\">Three</span></p>", nil, "phone heading 3")
    rt("<h1>One</h1><h4>Four</h4>", "<p><span style=\"font-size: 26.0px;\"><b>One</b></span></p><p><span style=\"font-size: 16.5px;\"><b>Four</b></span></p>", "h tags")
    rt("<p><span style=\"font-size: 2.0em;\"><b>Em</b></span></p>", "<p><span style=\"font-size: 26.0px;\"><b>Em</b></span></p>", "em heading")
    rt("<ul><li>a</li><li>b</li></ul><ol><li>x</li><li>y</li></ol>", nil, "lists")
    rt("<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>", nil, "nested list")
    rt("<ul><li>a</li><ul><li>b</li></ul></ul><ul><li>c</li></ul>", "<ul><li>a<ul><li>b</li></ul></li><li>c</li></ul>", "phone nested list")
    rt("<p>x <a href=\"https://example.com/a?b=1&amp;c=2\">Dayline</a></p>", nil, "link")
    rt("<p><code>let x</code> y</p>", nil, "inline code")
    rt("<p style=\"text-align: center;\">c</p><p style=\"text-align: right;\">r</p>", nil, "alignment")
    rt("<p>\u{2610} a</p><p>\u{2611}\u{FE0E} b</p>", nil, "checklist lines")
    rt("<p>a</p><br><p>b</p>", nil, "empty line")
    rt("<p>a &amp; b &lt; c &gt; d</p>", nil, "entities")
    rt("<p><strong>s</strong> <em>e</em> <del>d</del></p>", "<p><b>s</b> <i>e</i> <s>d</s></p>", "other tag names")
    rt("<p><span style=\"color: #1A73E8\">x</span></p>", "<p><span style=\"color: rgba(26, 115, 232, 1.0);\">x</span></p>", "hex colour")
    rt("<p><mark>m</mark></p>", "<p><span style=\"color: rgba(31, 31, 31, 1.0); background: rgba(255, 241, 118, 1.0);\">m</span></p>", "mark")
    rt("line one\nline two", "<p>line one</p><p>line two</p>", "plain text note")
    rt("", "", "empty note")
    rt("<p>a<br>b</p>", nil, "line break")
    rt("<hr>", nil, "divider")
    rt("<blockquote><p>q <b>b</b></p><p>two</p></blockquote>", nil, "quote")
    rt("<blockquote><p>one</p></blockquote><blockquote><p>two</p></blockquote>", nil, "two quotes stay two")
    rt("<div class=\"callout\" data-kind=\"warning\"><p>hot</p></div>", nil, "callout")
    rt("<pre><code class=\"language-swift\">let a = 1 &lt; 2\n  indented\n\nblank above</code></pre>", nil, "code block")
    rt("<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2 &amp; 3</td></tr></table>", nil, "table")
    rt("<table><tr><td>a</td><td></td></tr></table>", nil, "table without header, empty cell")
    let mixed = "<p>Intro <b>bold</b></p><blockquote><p>Quoted</p></blockquote><div class=\"callout\" data-kind=\"tip\"><p>Careful</p></div>" +
        "<pre><code class=\"language-kotlin\">val a = 1</code></pre><table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table><hr><p>Outro</p>"
    rt(mixed, nil, "every block")
    rt("<p>\u{1F600} emoji \u{1F469}\u{200D}\u{1F4BB} and RTL \u{05E9}\u{05DC}\u{05D5}\u{05DD}</p>", nil, "emoji and right-to-left")
    rt("<p><b><i><u>all</u></i></b></p>", "<p><u><i><b>all</b></i></u></p>", "nested inline")
    rt("<p>unclosed <b>bold</p><p>next</p>", "<p>unclosed <b>bold</b></p><p>next</p>", "unclosed tag")
    for junk in ["<", "<<p>>", "<p", "</p>", "<b></i>", "<ul><li>", "<table><tr><td>x", "<pre><code>", "&#99999999;", "<span style=\"color:\">x</span>",
                 String(repeating: "<b>", count: 300) + "deep", "<p>" + String(repeating: "x", count: 20000) + "</p>"] {
        _ = roundTrip(junk); _ = roundTrip(roundTrip(junk))
    }
    passed += 1

    // MARK: Colours: never white on white, never black on black
    func inkRuns(_ a: NSAttributedString) -> [NSColor] {
        var out: [NSColor] = []
        a.enumerateAttributes(in: NSRange(location: 0, length: a.length)) { at, _, _ in
            if at[.dlColor] == nil && at[.dlHighlight] == nil { out.append(at[.foregroundColor] as? NSColor ?? .clear) }
        }
        return out
    }
    let sample = "<p>plain</p><blockquote><p>quote</p></blockquote><pre><code>code</code></pre><table><tr><td>cell</td></tr></table>"
    check(inkRuns(NoteHTML.attributed(from: sample, style: light)).allSatisfy { $0.isClose(to: light.ink) }, "light theme: all plain text is dark ink")
    check(inkRuns(NoteHTML.attributed(from: sample, style: dark)).allSatisfy { $0.isClose(to: dark.ink) }, "dark theme: all plain text is light ink")
    let hl = NoteHTML.attributed(from: "<p><span style=\"color: rgba(31, 31, 31, 1.0); background: rgba(255, 245, 157, 1.0);\">hi</span></p>", style: dark)
    check((hl.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.isClose(to: NoteStyle.highlightInk) == true, "dark theme: highlighted text stays dark")

    // A new note: typing gets ink in both themes, and switching theme recolours it.
    let tv = NoteTextView.make(style: light)
    tv.ownUndoManager = UndoManager()
    tv.load(html: "")
    tv.insertText("Typed into a new note.", replacementRange: tv.selectedRange())
    check(inkRuns(tv.textStorage!).allSatisfy { $0.isClose(to: light.ink) } && !inkRuns(tv.textStorage!).isEmpty, "new note: typed text is dark in light theme")
    tv.setStyle(dark)
    check(inkRuns(tv.textStorage!).allSatisfy { $0.isClose(to: dark.ink) }, "new note: text turns light in dark theme")
    tv.insertText(" More.", replacementRange: NSRange(location: tv.string.utf16.count, length: 0))
    check(inkRuns(tv.textStorage!).allSatisfy { $0.isClose(to: dark.ink) }, "dark theme: typed text is light")
    tv.setStyle(light)
    check(inkRuns(tv.textStorage!).allSatisfy { $0.isClose(to: light.ink) }, "back to light: all text dark again")
    eq(tv.appearance?.name, .aqua, "text view appearance follows the theme")
    // Text that arrives with a stray colour (white from another app) is recoloured.
    tv.textStorage!.append(NSAttributedString(string: " white", attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 15)]))
    check(inkRuns(tv.textStorage!).allSatisfy { $0.isClose(to: light.ink) }, "stray white text is recoloured to ink")

    // MARK: Paste from other apps keeps only basic styles
    let foreign = NSMutableAttributedString(string: "Big white bold", attributes: [.foregroundColor: NSColor.white, .backgroundColor: NSColor.black,
                                                                                    .font: NSFont.boldSystemFont(ofSize: 30)])
    let clean = tv.sanitize(foreign)
    check((clean.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.isClose(to: light.ink) == true, "paste: colour dropped")
    check(clean.attribute(.backgroundColor, at: 0, effectiveRange: nil) == nil, "paste: background dropped")
    let pf = clean.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
    check(pf?.pointSize == NoteStyle.bodySize && NSFontManager.shared.traits(of: pf!).contains(.boldFontMask), "paste: size dropped, bold kept")
    let pb = NSPasteboard(name: NSPasteboard.Name("dayline-checks-\(UUID().uuidString)"))
    pb.clearContents()
    pb.setData(foreign.rtf(from: NSRange(location: 0, length: foreign.length)), forType: .rtf)
    tv.load(html: "<p>x</p>")
    _ = tv.readSelection(from: pb, type: .rtf)
    eq(tv.html, "<p>x<b>Big white bold</b></p>", "paste RTF: text kept, colours gone")
    check(inkRuns(tv.textStorage!).allSatisfy { $0.isClose(to: light.ink) }, "paste RTF: ink colour")
    // Copy and paste between notes keeps blocks.
    tv.load(html: "<blockquote><p>q</p></blockquote>")
    tv.setSelectedRange(NSRange(location: 0, length: 1))
    pb.clearContents(); _ = tv.writeSelection(to: pb, type: .daylineNote)
    eq(pb.string(forType: .daylineNote), "<blockquote><p>q</p></blockquote>", "copy writes note HTML")
    pb.releaseGlobally()

    // MARK: Commands
    func doc(_ html: String, select: NSRange? = nil) -> NoteTextView {
        let t = NoteTextView.make(style: light)
        t.ownUndoManager = UndoManager()
        t.load(html: html)
        if let select { t.setSelectedRange(select) }
        return t
    }
    func all(_ t: NoteTextView) { t.setSelectedRange(NSRange(location: 0, length: t.string.utf16.count)) }

    var t = doc("<p>Title</p>", select: NSRange(location: 2, length: 0))
    t.setHeading(2); eq(t.html, "<p><span style=\"font-size: 21.0px;\"><b>Title</b></span></p>", "heading 2")
    t.setHeading(2); eq(t.html, "<p>Title</p>", "heading 2 again: body")
    t.setHeading(5); eq(t.html, "<p><span style=\"font-size: 15.5px;\"><b>Title</b></span></p>", "heading 5")
    t.setHeading(0); eq(t.html, "<p>Title</p>", "body text")

    t = doc("<p>one two</p>", select: NSRange(location: 4, length: 3))
    t.toggleTrait(.boldFontMask); eq(t.html, "<p>one <b>two</b></p>", "bold")
    t.toggleTrait(.boldFontMask); eq(t.html, "<p>one two</p>", "bold off")
    t.toggleTrait(.italicFontMask); t.toggleLine(.underlineStyle); t.toggleLine(.strikethroughStyle)
    eq(t.html, "<p>one <s><u><i>two</i></u></s></p>", "italic, underline, strikethrough")
    t.clearFormatting(); eq(t.html, "<p>one two</p>", "clear formatting")
    t.setTextColor(NoteStyle.textColors[0]); eq(t.html, "<p>one <span style=\"color: rgba(217, 48, 37, 1.0);\">two</span></p>", "text colour")
    t.setTextColor(nil); eq(t.html, "<p>one two</p>", "text colour off")
    t.setHighlight(NoteStyle.highlightColors[1]); eq(t.html, "<p>one <span style=\"color: rgba(31, 31, 31, 1.0); background: rgba(165, 214, 167, 1.0);\">two</span></p>", "highlight")
    t.setHighlight(nil); eq(t.html, "<p>one two</p>", "highlight off")
    t.toggleInlineCode(); eq(t.html, "<p>one <code>two</code></p>", "inline code")
    t.toggleInlineCode(); eq(t.html, "<p>one two</p>", "inline code off")
    t.setLink(URL(string: "https://dayline.app")); eq(t.html, "<p>one <a href=\"https://dayline.app\">two</a></p>", "link")
    t.setLink(nil); eq(t.html, "<p>one two</p>", "link removed")
    // Typing after choosing a colour with nothing selected.
    t = doc("<p>a</p>", select: NSRange(location: 1, length: 0))
    t.setTextColor(NoteStyle.textColors[4]); t.insertText("b", replacementRange: t.selectedRange())
    eq(t.html, "<p>a<span style=\"color: rgba(26, 115, 232, 1.0);\">b</span></p>", "typing in a chosen colour")
    t.setTextColor(nil); t.insertText("c", replacementRange: t.selectedRange())
    eq(t.html, "<p>a<span style=\"color: rgba(26, 115, 232, 1.0);\">b</span>c</p>", "back to ink while typing")

    t = doc("<p>a</p><p>b</p>"); all(t)
    t.toggleList(ordered: false); eq(t.html, "<ul><li>a</li><li>b</li></ul>", "bullets")
    all(t); t.toggleList(ordered: true); eq(t.html, "<ol><li>a</li><li>b</li></ol>", "numbers")
    eq(t.string, "\t1.\ta\n\t2.\tb", "numbers are shown 1, 2")
    t.setSelectedRange(NSRange(location: t.string.utf16.count, length: 0))
    t.indent(1); eq(t.html, "<ol><li>a<ol><li>b</li></ol></li></ol>", "indent")
    t.indent(-1); eq(t.html, "<ol><li>a</li><li>b</li></ol>", "outdent")
    all(t); t.toggleList(ordered: true); eq(t.html, "<p>a</p><p>b</p>", "list off")
    all(t); t.toggleChecklist(); eq(t.html, "<p>\u{2610} a</p><p>\u{2610} b</p>", "checklist")
    t.toggleCheckbox(near: 0); eq(t.html, "<p>\u{2611}\u{FE0E} a</p><p>\u{2610} b</p>", "tick a box")
    all(t); t.toggleChecklist(); eq(t.html, "<p>a</p><p>b</p>", "checklist off (ticked or not)")
    t.setSelectedRange(NSRange(location: 3, length: 0)); t.toggleChecklist(); eq(t.html, "<p>a</p><p>\u{2610} b</p>", "checklist on one line")

    // Return key behaviour.
    t = doc("<p>\u{2610} milk</p>"); t.setSelectedRange(NSRange(location: t.string.utf16.count, length: 0))
    t.insertNewline(nil); t.insertText("eggs", replacementRange: t.selectedRange())
    eq(t.html, "<p>\u{2610} milk</p><p>\u{2610} eggs</p>", "return continues a checklist")
    t.insertNewline(nil); t.insertNewline(nil)
    eq(t.html, "<p>\u{2610} milk</p><p>\u{2610} eggs</p>", "return on an empty box ends the checklist")
    t = doc("<h2>Head</h2>"); t.setSelectedRange(NSRange(location: 4, length: 0))
    t.insertNewline(nil); t.insertText("body", replacementRange: t.selectedRange())
    eq(t.html, "<p><span style=\"font-size: 21.0px;\"><b>Head</b></span></p><p>body</p>", "line after a heading is body text")
    t = doc("<blockquote><p>q</p></blockquote>"); t.setSelectedRange(NSRange(location: 1, length: 0))
    t.insertNewline(nil); t.insertText("r", replacementRange: t.selectedRange())
    eq(t.html, "<blockquote><p>q</p><p>r</p></blockquote>", "return inside a quote stays in it")
    t.insertNewline(nil); t.insertNewline(nil); t.insertText("out", replacementRange: t.selectedRange())
    eq(t.html, "<blockquote><p>q</p><p>r</p></blockquote><p>out</p>", "return on an empty quote line leaves it")
    t = doc("<pre><code>a</code></pre>"); t.setSelectedRange(NSRange(location: 1, length: 0))
    t.insertNewline(nil); t.insertText("  b", replacementRange: t.selectedRange())
    eq(t.html, "<pre><code>a\n  b</code></pre>", "return inside code")

    // Blocks.
    t = doc("<p>a</p><p>b</p>"); all(t)
    t.toggleBlock("quote"); eq(t.html, "<blockquote><p>a</p><p>b</p></blockquote>", "quote")
    all(t); t.toggleBlock("quote"); eq(t.html, "<p>a</p><p>b</p>", "quote off")
    all(t); t.toggleBlock("callout:tip"); eq(t.html, "<div class=\"callout\" data-kind=\"tip\"><p>a</p><p>b</p></div>", "callout")
    all(t); t.toggleBlock("callout:warning"); eq(t.html, "<div class=\"callout\" data-kind=\"warning\"><p>a</p><p>b</p></div>", "callout kind change")
    all(t); t.toggleBlock("callout:warning"); eq(t.html, "<p>a</p><p>b</p>", "callout off")
    t = doc("<p>x = <b>1</b></p><p>y</p>"); all(t)
    t.toggleBlock("code:"); eq(t.html, "<pre><code>x = 1\ny</code></pre>", "code block from text")
    all(t); t.toggleBlock("code:"); eq(t.html, "<p>x = 1</p><p>y</p>", "code block off")
    t = doc("<p>a</p>"); t.setSelectedRange(NSRange(location: 1, length: 0))
    t.insertDivider(); t.insertText("b", replacementRange: t.selectedRange())
    eq(t.html, "<p>a</p><hr><p>b</p>", "divider")
    t = doc("<p>a</p>"); t.setSelectedRange(NSRange(location: 1, length: 0))
    t.insertTable(rows: 2, columns: 2)
    t.insertText("H1", replacementRange: t.selectedRange()); t.insertTab(nil); t.insertText("H2", replacementRange: t.selectedRange())
    t.insertTab(nil); t.insertText("c", replacementRange: t.selectedRange()); t.insertTab(nil); t.insertText("d", replacementRange: t.selectedRange())
    eq(t.html, "<p>a</p><table><tr><th>H1</th><th>H2</th></tr><tr><td>c</td><td>d</td></tr></table>", "table typing and tab")
    t.insertTab(nil); t.insertText("e", replacementRange: t.selectedRange())
    eq(t.html, "<p>a</p><table><tr><th>H1</th><th>H2</th></tr><tr><td>c</td><td>d</td></tr><tr><td>e</td><td></td></tr></table>", "tab in the last cell adds a row")
    t.editTable(.addColumn); eq(t.html, "<p>a</p><table><tr><th>H1</th><th></th><th>H2</th></tr><tr><td>c</td><td></td><td>d</td></tr><tr><td>e</td><td></td><td></td></tr></table>", "add column after the caret's column")
    t.editTable(.deleteRow); eq(t.html, "<p>a</p><table><tr><th>H1</th><th></th><th>H2</th></tr><tr><td>c</td><td></td><td>d</td></tr></table>", "delete row")
    t.editTable(.deleteColumn); eq(t.html, "<p>a</p><table><tr><th>H1</th><th>H2</th></tr><tr><td>c</td><td>d</td></tr></table>", "delete column")
    t.editTable(.toggleHeader); eq(t.html, "<p>a</p><table><tr><td>H1</td><td>H2</td></tr><tr><td>c</td><td>d</td></tr></table>", "header off")
    t.editTable(.delete); eq(t.html, "<p>a</p>", "delete table")

    // Moving lines.
    t = doc("<p>a</p><p>b</p><p>c</p>"); t.setSelectedRange(NSRange(location: t.string.utf16.count, length: 0))
    t.moveLines(up: true); eq(t.html, "<p>a</p><p>c</p><p>b</p>", "move up")
    t.moveLines(up: true); eq(t.html, "<p>c</p><p>a</p><p>b</p>", "move up again")
    t.moveLines(up: true); eq(t.html, "<p>c</p><p>a</p><p>b</p>", "move up at the top does nothing")
    t.moveLines(up: false); t.moveLines(up: false); eq(t.html, "<p>a</p><p>b</p><p>c</p>", "move down")
    t.moveLines(up: false); eq(t.html, "<p>a</p><p>b</p><p>c</p>", "move down at the end does nothing")

    // Wiki links.
    t = doc("<p>see </p>"); t.setSelectedRange(NSRange(location: 4, length: 0))
    t.insertWikiLink(); t.insertText("Plan", replacementRange: t.selectedRange())
    eq(t.html, "<p>see [[Plan]]</p>", "wiki link")
    eq(t.wikiTitle(at: 7), "Plan", "wiki link title under the caret")

    // Undo returns to the start after many commands.
    t = doc(mixed)
    let before = t.html
    all(t); t.toggleTrait(.boldFontMask); t.setSelectedRange(NSRange(location: 2, length: 0)); t.setHeading(1); t.toggleList(ordered: false)
    t.setSelectedRange(NSRange(location: 0, length: 3)); t.setTextColor(NoteStyle.textColors[2]); t.toggleBlock("quote"); t.moveLines(up: false)
    while t.ownUndoManager!.canUndo { t.ownUndoManager!.undo() }
    eq(NoteFormat.split(t.html), NoteFormat.split(before), "undo everything gives the note back")

    // Random commands never crash and always give HTML that reads back the same.
    var stable = true
    for seed: UInt64 in [20261119, 7, 42, 1999, 31337] {
    var rng = SeededRandom(seed: seed)
    t = doc(seed % 2 == 0 ? mixed : "<p>plain start</p>")
    for step in 0..<400 {
        let len = t.string.utf16.count
        let a = len == 0 ? 0 : Int(rng.next() % UInt64(len + 1))
        let b = min(len, a + Int(rng.next() % 12))
        t.setSelectedRange(NSRange(location: a, length: b - a))
        switch rng.next() % 24 {
        case 0: t.toggleTrait(.boldFontMask)
        case 1: t.toggleTrait(.italicFontMask)
        case 2: t.toggleLine(.underlineStyle)
        case 3: t.setHeading(Int(rng.next() % 7))
        case 4: t.setTextColor(rng.next() % 2 == 0 ? nil : NoteStyle.textColors[Int(rng.next() % 8)])
        case 5: t.setHighlight(rng.next() % 2 == 0 ? nil : NoteStyle.highlightColors[Int(rng.next() % 5)])
        case 6: t.toggleList(ordered: rng.next() % 2 == 0)
        case 7: t.toggleChecklist()
        case 8: t.indent(rng.next() % 2 == 0 ? 1 : -1)
        case 9: t.toggleBlock(["quote", "callout:note", "callout:caution", "code:"][Int(rng.next() % 4)])
        case 10: t.insertDivider()
        case 11: t.insertTable(rows: 1 + Int(rng.next() % 3), columns: 1 + Int(rng.next() % 3))
        case 12: t.editTable([.addRow, .addColumn, .deleteRow, .deleteColumn, .toggleHeader][Int(rng.next() % 5)])
        case 13: t.moveLines(up: rng.next() % 2 == 0)
        case 14: t.insertNewline(nil)
        case 15: t.insertTab(nil)
        case 16: t.insertText(["x", "Hello ", "☐ ", "#tag ", "[[Link]]", "\u{1F600}", "<b>&"][Int(rng.next() % 7)], replacementRange: t.selectedRange())
        case 17: t.deleteBackward(nil)
        case 18: t.toggleInlineCode()
        case 19: t.setAlignment([.natural, .center, .right][Int(rng.next() % 3)])
        case 20: t.clearFormatting()
        case 21: t.toggleCheckbox(near: a)
        case 22: t.setStyle(rng.next() % 2 == 0 ? dark : light)
        default: t.deleteForward(nil)
        }
        let h = t.html
        if roundTrip(h) != h { stable = false; print("FAIL fuzz step \(step): not stable\n  \(h)\n  \(roundTrip(h))"); break }
        if !inkRuns(t.textStorage!).allSatisfy({ $0.isClose(to: t.style.ink) }) { stable = false; print("FAIL fuzz step \(step): text not in ink"); break }
    }
    if !stable { print("  (seed \(seed))"); break }
    }
    check(stable, "random editing stays readable and stable")
}

/// A small deterministic random generator, so a failing fuzz run can be repeated.
struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Quotes, callouts and code blocks are really laid out as blocks (indented, shaded), and the text fits the view.
@MainActor
func runBlockLayoutChecks() {
    let tv = NoteTextView.make(style: NoteStyle(dark: false))
    tv.frame = NSRect(x: 0, y: 0, width: 500, height: 400)
    tv.load(html: "<p>before</p><blockquote><p>quoted</p></blockquote><div class=\"callout\" data-kind=\"tip\"><p>call</p></div><pre><code>code</code></pre><table><tr><td>alpha</td><td>zulu</td></tr></table><p>after</p>")
    let ts = tv.textStorage!, lm = tv.layoutManager!
    lm.ensureLayout(for: tv.textContainer!)
    func frag(_ word: String) -> NSRect {
        let r = (ts.string as NSString).range(of: word)
        return lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: r.location), effectiveRange: nil)
    }
    eq(frag("before").minX, 0, "body text starts at the margin")
    check(frag("quoted").minX >= 15, "quote is indented past its bar (x = \(frag("quoted").minX))")
    check(frag("call").minX >= 12 && frag("call").maxX <= 500, "callout is padded and fits")
    check(frag("code").minX >= 10, "code block is padded")
    check(frag("zulu").minX > 200 && frag("zulu").maxX <= 500, "table's second column is inside the view")
    for w in ["quoted", "call", "code", "after"] { check(frag(w).maxX <= 500.5, "\(w) fits the width") }
}


/// Paste (⌘V) from other apps and between notes, through the same path the Edit menu uses.
@MainActor
func runPasteChecks() {
    let light = NoteStyle(dark: false)
    let pb = NSPasteboard(name: NSPasteboard.Name("dayline-paste-\(UUID().uuidString)"))
    defer { pb.releaseGlobally() }
    func paste(into html: String, at loc: Int) -> NoteTextView {
        let d = NoteTextView.make(style: light); d.ownUndoManager = UndoManager(); d.load(html: html)
        d.setSelectedRange(NSRange(location: loc, length: 0))
        _ = d.readSelection(from: pb)
        return d
    }
    func fonts(_ d: NoteTextView) -> Set<CGFloat> {
        var out = Set<CGFloat>()
        d.textStorage!.enumerateAttribute(.font, in: NSRange(location: 0, length: d.textStorage!.length)) { v, _, _ in out.insert((v as? NSFont)?.pointSize ?? 0) }
        return out
    }
    // A web page: headings and lists become the note's own, its fonts, colours and spacing don't come along.
    let web = "<meta charset='utf-8'><style>p{color:red}</style><h2 style='font-family: Helvetica; color: #fff'>Title</h2><p style='margin: 0 0 12px; color: red'>Para one with <b>bold</b> and <span style=\"font-weight: 700; font-size: 30px; color: white\">heavy</span>.</p><ul><li>x</li><li>y</li></ul><ol><li>n</li></ol>"
    pb.clearContents(); pb.setString(web, forType: .html); pb.setString("Title", forType: .string)
    var d = paste(into: "<p>Hello</p><p></p>", at: 6)
    eq(d.html, "<p>Hello</p><p><span style=\"font-size: 21.0px;\"><b>Title</b></span></p><br><p>Para one with <b>bold</b> and <b>heavy</b>.</p><br><ul><li>x</li><li>y</li></ul><br><ol><li>n</li></ol>", "paste web HTML: structure kept, look dropped, one empty line between blocks")
    check(fonts(d).isSubset(of: [NoteStyle.bodySize, 21]), "paste web HTML: only the note's sizes")
    // Mid-sentence, the first line takes the line's size (it was left at 21 pt but saved as body text).
    d = paste(into: "<p>Hello world</p>", at: 6)
    check(d.html.hasPrefix("<p>Hello <b>Title</b></p>") && fonts(d).isSubset(of: [NoteStyle.bodySize]), "paste heading mid-line: body size")
    // Google Docs wraps everything in <b style="font-weight:normal">.
    pb.clearContents(); pb.setString("<b style=\"font-weight:normal;\" id=\"docs-internal-guid-1\"><p dir=\"ltr\"><span style=\"font-size:11pt;font-family:Arial;color:#000000;font-weight:400\">Plain </span><span style=\"font-weight:700\">strong</span></p></b>", forType: .html)
    eq(paste(into: "<p></p>", at: 0).html, "<p>Plain <b>strong</b></p>", "paste Google Docs: not all bold")
    // RTF (TextEdit, Pages) through ⌘V: the note's font, not Georgia 14.
    pb.clearContents()
    let ext = NSAttributedString(string: "Title\nPara one.\n", attributes: [.font: NSFont(name: "Georgia", size: 14)!])
    pb.setData(ext.rtf(from: NSRange(location: 0, length: ext.length)), forType: .rtf); pb.setString(ext.string, forType: .string)
    d = paste(into: "<p>Hello world</p>", at: 6)
    eq(d.html, "<p>Hello Title</p><p>Para one.</p><p>world</p>", "paste RTF with ⌘V: text kept")
    eq(fonts(d), [NoteStyle.bodySize], "paste RTF with ⌘V: the note's font size")
    check((d.textStorage!.attribute(.font, at: 7, effectiveRange: nil) as? NSFont)?.familyName != "Georgia", "paste RTF with ⌘V: the note's font")

    // Mac apps (Notes, TextEdit, Mail) send AppKit's HTML: a whole page, paragraphs with no margins.
    let mac = NSAttributedString(string: "First line\nSecond line\n\nAfter a gap\n", attributes: [.font: NSFont.systemFont(ofSize: 13)])
    pb.clearContents(); pb.setString(String(data: try! mac.data(from: NSRange(location: 0, length: mac.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.html]), encoding: .utf8)!, forType: .html); pb.setString(mac.string, forType: .string)
    eq(paste(into: "<p></p>", at: 0).html, "<p>First line</p><p>Second line</p><br><p>After a gap</p>", "paste from a Mac app: no line above it, lines stay together, its empty line kept")
    eq(paste(into: "<p>Hello</p><p></p>", at: 6).html.hasPrefix("<p>Hello</p><p>First line</p>"), true, "paste from a Mac app under text: no line above it")
    // Fragments wrapped in <html><body> and comments; Google Docs paragraphs with no margins.
    pb.clearContents(); pb.setString("<html><body>\n<!--StartFragment--><p>A</p><p>B</p><!--EndFragment-->\n</body></html>", forType: .html)
    eq(paste(into: "<p></p>", at: 0).html, "<p>A</p><br><p>B</p>", "paste a wrapped fragment: no line above it")
    pb.clearContents(); pb.setString("<meta charset=\"utf-8\"><b style=\"font-weight:normal;\" id=\"docs-internal-guid-2\"><p dir=\"ltr\" style=\"line-height:1.38;margin-top:0pt;margin-bottom:0pt;\"><span>One</span></p><p dir=\"ltr\" style=\"line-height:1.38;margin-top:0pt;margin-bottom:0pt;\"><span>Two</span></p><br><p dir=\"ltr\" style=\"line-height:1.38;margin-top:0pt;margin-bottom:0pt;\"><span>Three</span></p></b>", forType: .html)
    eq(paste(into: "<p></p>", at: 0).html, "<p>One</p><p>Two</p><br><p>Three</p>", "paste Google Docs paragraphs: no added gaps, its empty line kept")

    // Tables: pasted lines stay in the cell; a spreadsheet's cells fill the table; rows and columns move.
    let tbl = "<table><tr><th>A</th><th>B</th></tr><tr><td>x</td><td>y</td></tr></table>"
    let xAt: Int = { let t = NoteTextView.make(style: light); t.load(html: tbl); return (t.string as NSString).range(of: "x").location }()
    pb.clearContents(); pb.setString("one\ntwo\n", forType: .string)
    eq(paste(into: tbl, at: xAt + 1).html, "<table><tr><th>A</th><th>B</th></tr><tr><td>xone two</td><td>y</td></tr></table>", "paste lines into a table cell: one line in that cell")
    pb.clearContents(); pb.setString("<p><b>Bold</b> line</p><p>next</p>", forType: NSPasteboard.PasteboardType("com.dayline.note-html")); pb.setString("Bold line\nnext", forType: .string)
    eq(paste(into: tbl, at: xAt).html, "<table><tr><th>A</th><th>B</th></tr><tr><td><b>Bold</b> line nextx</td><td>y</td></tr></table>", "paste note text into a cell: one line, its bold kept")
    pb.clearContents(); pb.setString("1\t2\t3\n4\t5\t6\n", forType: .string)
    eq(paste(into: tbl, at: xAt).html, "<table><tr><th>A</th><th>B</th><th></th></tr><tr><td>1</td><td>2</td><td>3</td></tr><tr><td>4</td><td>5</td><td>6</td></tr></table>", "paste spreadsheet cells: fill from the cell, adding rows and columns")
    pb.clearContents(); pb.setString("<table><tr><td>p</td><td>q</td></tr></table>", forType: .html); pb.setString("p\tq", forType: .string)
    eq(paste(into: tbl, at: xAt).html, "<table><tr><th>A</th><th>B</th></tr><tr><td>p</td><td>q</td></tr></table>", "paste copied table cells into a table")
    do {
        let t = NoteTextView.make(style: light); t.ownUndoManager = UndoManager(); t.load(html: tbl)
        t.setSelectedRange(NSRange(location: xAt, length: 0)); t.editTable(.moveRowUp)
        eq(t.html, "<table><tr><th>x</th><th>y</th></tr><tr><td>A</td><td>B</td></tr></table>", "move a row up")
        t.editTable(.addColumnLeft); t.editTable(.addRowAbove)
        eq(t.html, "<table><tr><th></th><th></th><th></th></tr><tr><td></td><td>x</td><td>y</td></tr><tr><td></td><td>A</td><td>B</td></tr></table>", "insert a column left and a row above")
    }

    // Right-click in a table: its menu first, with the caret moved to the clicked cell.
    do {
        let t = NoteTextView.make(style: light); t.ownUndoManager = UndoManager()
        t.frame = NSRect(x: 0, y: 0, width: 500, height: 300); t.textContainer?.containerSize = NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        w.contentView = t
        t.load(html: "<p>Before</p>" + tbl)
        t.layoutManager!.ensureLayout(for: t.textContainer!)
        let yAt = (t.string as NSString).range(of: "y").location
        let rect = t.layoutManager!.boundingRect(forGlyphRange: t.layoutManager!.glyphRange(forCharacterRange: NSRange(location: yAt, length: 1), actualCharacterRange: nil), in: t.textContainer!)
        let pt = t.convert(NSPoint(x: rect.midX + t.textContainerOrigin.x, y: rect.midY + t.textContainerOrigin.y), to: nil)
        let ev = NSEvent.mouseEvent(with: .rightMouseDown, location: pt, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let titles = t.menu(for: ev)?.items.map(\.title) ?? []
        check(titles.starts(with: ["Insert Row Above", "Insert Row Below", "Insert Column Left", "Insert Column Right"]) && titles.contains("Header Row") && titles.contains("Delete Table"), "right-click in a table: the table menu (\(titles.prefix(4)))")
        check(t.currentCell.map { $0 == (1, 1) } ?? false, "right-click in a table: caret in the clicked cell")
        t.setSelectedRange(NSRange(location: 2, length: 0))
        let outside = t.convert(NSPoint(x: 10 + t.textContainerOrigin.x, y: 8 + t.textContainerOrigin.y), to: nil)
        let ev2 = NSEvent.mouseEvent(with: .rightMouseDown, location: outside, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        check(!(t.menu(for: ev2)?.items.map(\.title) ?? []).contains("Insert Row Above"), "right-click outside a table: the usual menu")
    }

    // Copying from a table: text inside one cell is copied as text; several cells as just those cells,
    // so pasting them blanks nothing (the copy used to carry an empty row for every row above it).
    do {
        let big = "<table><tr><th>A</th><th>B</th></tr><tr><td>r1a</td><td>r1b</td></tr><tr><td>r2a</td><td>r2b</td></tr><tr><td>r3a</td><td>r3b</td></tr></table>"
        let src = NoteTextView.make(style: light); src.load(html: big)
        let s2 = src.string as NSString
        func copy(_ r: NSRange) -> String? {
            pb.clearContents(); src.setSelectedRange(r); _ = src.writeSelection(to: pb, types: src.writablePasteboardTypes)
            return pb.string(forType: NSPasteboard.PasteboardType("com.dayline.note-html"))
        }
        let r1b: Int = { let t = NoteTextView.make(style: light); t.load(html: big); return (t.string as NSString).range(of: "r1b").location }()
        eq(copy(s2.range(of: "r3a")), "<p>r3a</p>", "copy inside one cell: text, not a table")
        eq(copy(NSUnionRange(s2.range(of: "r2a"), s2.range(of: "r2b"))), "<table><tr><td>r2a</td><td>r2b</td></tr></table>", "copy two cells: just those cells")
        eq(paste(into: big, at: r1b).html, "<table><tr><th>A</th><th>B</th><th></th></tr><tr><td>r1a</td><td>r2a</td><td>r2b</td></tr><tr><td>r2a</td><td>r2b</td><td></td></tr><tr><td>r3a</td><td>r3b</td><td></td></tr></table>", "paste copied cells: fill from the cell, blank nothing else")
    }
    // Empty lines at the start of what was copied don't come along (a new note stays gap-free at the top).
    pb.clearContents(); pb.setString("<br><p>A</p><p>B</p>", forType: NSPasteboard.PasteboardType("com.dayline.note-html")); pb.setString("\nA\nB", forType: .string)
    eq(paste(into: "", at: 0).html, "<p>A</p><p>B</p>", "paste a copy that starts with an empty line: no gap at the top")
    pb.clearContents(); pb.setString("\n\nPlain\n", forType: .string)
    eq(paste(into: "", at: 0).html, "<p>Plain</p>", "paste plain text that starts with empty lines: no gap at the top")
    pb.clearContents(); pb.setString("<table><tr><td></td><td>b</td></tr></table>", forType: .html); pb.setString("\tb", forType: .string)
    eq(paste(into: "", at: 0).html, "<table><tr><td></td><td>b</td></tr></table>", "paste a table whose first cell is empty: the cell stays")

    // An empty line above a table can be deleted: Backspace in the first cell, Delete on the line, Backspace on it at the top.
    do {
        let tblTop = "<br><table><tr><td>a</td><td>b</td></tr></table>"
        func ed(_ at: Int) -> NoteTextView { let t = NoteTextView.make(style: light); t.ownUndoManager = UndoManager(); t.load(html: tblTop); t.setSelectedRange(NSRange(location: at, length: 0)); return t }
        var t = ed(1); t.deleteBackward(nil); eq(t.html, "<table><tr><td>a</td><td>b</td></tr></table>", "Backspace in a table's first cell removes the empty line above")
        t = ed(0); t.deleteForward(nil); eq(t.html, "<table><tr><td>a</td><td>b</td></tr></table>", "Delete on an empty line above a table removes it")
        t = ed(0); t.deleteBackward(nil); eq(t.html, "<table><tr><td>a</td><td>b</td></tr></table>", "Backspace on an empty first line removes it")
        t = NoteTextView.make(style: light); t.ownUndoManager = UndoManager(); t.load(html: "<p>x</p><table><tr><td>a</td></tr></table>"); t.setSelectedRange(NSRange(location: 2, length: 0)); t.deleteBackward(nil)
        check(t.html.contains("<p>x</p>"), "Backspace at a table's start after text: the text stays")
    }
    // Highlights: kept when saved and loaded again, and tinted through the selection.
    do {
        let t = NoteTextView.make(style: light); t.ownUndoManager = UndoManager(); t.load(html: "<p>one two</p>")
        t.setSelectedRange(NSRange(location: 4, length: 3)); t.setHighlight(NoteStyle.highlightColors[0])
        let saved = t.html
        check(saved.contains("background:"), "highlight saved (\(saved))")
        let back = NoteTextView.make(style: light); back.load(html: saved)
        check(back.textStorage!.attribute(.dlHighlight, at: 5, effectiveRange: nil) != nil, "highlight loaded again")
        let sel = t.selectedTextAttributes[.backgroundColor] as? NSColor
        check(sel.map { !$0.isClose(to: .selectedTextBackgroundColor) } ?? false, "selected highlight shows its colour")
        t.setSelectedRange(NSRange(location: 0, length: 3))
        check((t.selectedTextAttributes[.backgroundColor] as? NSColor).map { $0.isClose(to: .selectedTextBackgroundColor) } ?? true, "plain selection keeps the system colour")
    }

    // Formatting inside table cells is kept (highlight, bold, italic, links), and old plain cells read as before.
    do {
        let rich = "<table><tr><th>Topic</th><th>Level</th></tr><tr><td><b>Syllogisms</b> — <i>High</i></td><td><a href=\"https://x.dev\">link</a> &amp; more</td></tr></table>"
        let t = NoteTextView.make(style: light); t.ownUndoManager = UndoManager(); t.load(html: rich)
        eq(t.html, rich, "formatted cells load and save unchanged")
        let at = (t.string as NSString).range(of: "High").location
        t.setSelectedRange(NSRange(location: at, length: 4)); t.setHighlight(NoteStyle.highlightColors[0])
        let saved = t.html
        check(saved.contains("background: rgba(255, 241, 118") && saved.contains("<i>High</i>"), "highlight in a cell is saved (\(saved))")
        let back = NoteTextView.make(style: light); back.load(html: saved)
        eq(back.html, saved, "highlight in a cell survives loading again")
        back.setSelectedRange(NSRange(location: at, length: 0)); back.editTable(.addRow)
        check(back.html.contains("<i>High</i>") && back.html.contains("background:"), "adding a row keeps the cells' formatting")
        let old = NoteTextView.make(style: light); old.load(html: "<table><tr><td>Profit &amp; Loss</td><td>2 &lt; 3</td></tr></table>")
        eq(old.html, "<table><tr><td>Profit &amp; Loss</td><td>2 &lt; 3</td></tr></table>", "plain cells from older notes read as before")
    }

    // Claude / ChatGPT: the answer in a <div>, list items wrapped in <p>, line breaks between tags.
    let chat = "<div class=\"response\"><p>Intro line.</p>\n<h3>Section</h3>\n<ul>\n<li>\n<p><strong>First</strong> point</p>\n</li>\n<li>\n<p>Second point</p>\n<ul>\n<li>Nested</li>\n</ul>\n</li>\n</ul>\n<ol>\n<li><p>One</p><p>more</p></li>\n<li><p>Two</p></li>\n</ol>\n<p>After <b>list</b> and <i>a</i> <b>space</b>.</p>\n<table>\n<thead>\n<tr>\n<th>A</th>\n<th>B</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td>x</td>\n<td>y</td>\n</tr>\n</tbody>\n</table>\n<pre><code>  indented\n</code></pre></div>"
    pb.clearContents(); pb.setString(chat, forType: .html); pb.setString("plain", forType: .string)
    d = paste(into: "<p></p>", at: 0)
    check(d.html.hasPrefix("<p>Intro line.</p>"), "paste chat answer: no empty line before it")
    check(d.html.contains("<ul><li><b>First</b> point</li><li>Second point<ul><li>Nested</li></ul></li></ul>"), "paste chat answer: list items keep their text")
    check(d.html.contains("<ol><li>One<br>more</li><li>Two</li></ol>"), "paste chat answer: two paragraphs in an item, two lines")
    check(d.html.contains("<p>After <b>list</b> and <i>a</i> <b>space</b>.</p><br><table><tr><th>A</th><th>B</th></tr><tr><td>x</td><td>y</td></tr></table>"), "paste chat answer: text and table, one empty line between")
    check(!d.html.contains("<br><br>"), "paste chat answer: never two empty lines in a row")
    // Questions and answers as paragraphs, some already with an empty paragraph between: one empty line each.
    pb.clearContents(); pb.setString("<p><b>Q1</b> Why?</p><p>Because.</p><p><br></p><p><b>Q2</b> How?</p><p>Like this.</p>", forType: .html); pb.setString("plain", forType: .string)
    eq(paste(into: "<p></p>", at: 0).html.hasPrefix("<p><b>Q1</b> Why?</p><br><p>Because.</p><br><p><b>Q2</b> How?</p><br><p>Like this.</p>"), true, "paste paragraphs: one empty line between each")
    check(d.string.contains("  indented"), "paste chat answer: code keeps its spaces")
}
