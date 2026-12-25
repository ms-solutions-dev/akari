import CloudSync
import Foundation
import SourcesKit
import Testing

@testable import Features

/// Bookmarks and notes with an invented title (no real works in tests).
@Suite("Notizbuch")
@MainActor
struct NotebookTests {
    private let source = SourceID(provider: .grimmory, server: "buecher.example")
    private var title: Title {
        Title(identifier: TitleID(source: source, id: "leuchtturm"), kind: .book, name: "Der Leuchtturm im Nebel")
    }

    private func defaults() -> UserDefaults {
        let name = "notizbuch-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test("The same place twice takes the bookmark away again")
    func toggle() {
        let book = Notebook(persistence: defaults())
        let set = book.toggle(title, at: .position(cfi: "/6/4!/4/2", fraction: 0.31), label: "Kapitel 2 · 31 %")
        #expect(set != nil)
        #expect(book.marks(title.identifier).count == 1)
        // Half a percent off counts as the same place.
        #expect(book.toggle(title, at: .position(cfi: "/6/4!/4/8", fraction: 0.312), label: "x") == nil)
        #expect(book.marks(title.identifier).isEmpty)
    }

    @Test("Notes are trimmed, an empty note is no note; reading order by position")
    func notes() throws {
        let book = Notebook(persistence: defaults())
        let late = try #require(book.toggle(title, at: .position(cfi: "b", fraction: 0.8), label: "80 %"))
        _ = book.toggle(title, at: .position(cfi: "a", fraction: 0.2), label: "20 %")
        book.setNote("  Der Wärter lügt.  ", for: late.id, in: title.identifier)
        #expect(book.marks(title.identifier).map(\.label) == ["20 %", "80 %"])
        #expect(book.marks(title.identifier).last?.note == "Der Wärter lügt.")
        book.setNote("   ", for: late.id, in: title.identifier)
        #expect(book.marks(title.identifier).last?.note == nil)
    }

    @Test("A second start reads what was stored")
    func persisted() {
        let store = defaults()
        let first = Notebook(persistence: store)
        _ = first.toggle(title, at: .page(12, from: 80), label: "S. 12")
        #expect(Notebook(persistence: store).marks(title.identifier).map(\.label) == ["S. 12"])
    }

    @Test("Another device's entry arrives through the zone; a removal stays removed")
    func throughZone() throws {
        let zone = ProfileZone(file: nil, service: nil)
        let here = Notebook(persistence: defaults(), cloud: zone)
        let mark = try #require(here.toggle(title, at: .second(3725, from: 36000), label: "1:02:05"))
        #expect(zone.allRecords(ofType: CloudHub.settingType).map(\.name) == [Notebook.recordName(title.identifier)])
        let there = Notebook(persistence: defaults(), cloud: zone)
        #expect(there.marks(title.identifier).map(\.id) == [mark.id])
        here.remove(mark.id, in: title.identifier)
        #expect(Notebook(persistence: defaults(), cloud: zone).marks(title.identifier).isEmpty)
    }

    @Test("Search over title, place and note; filter by kind")
    func filtered() {
        let book = Notebook(persistence: defaults())
        let mark = book.toggle(title, at: .page(3, from: 10), label: "S. 3")
        book.setNote("Möwen über dem Kai", for: mark!.id, in: title.identifier)
        let all = book.all
        #expect(NotebookView.filtered(all, filter: .all, query: "mowen").count == 1)
        #expect(NotebookView.filtered(all, filter: .all, query: "Leuchtturm").count == 1)
        #expect(NotebookView.filtered(all, filter: .comics, query: "").isEmpty)
        #expect(NotebookView.filtered(all, filter: .books, query: "").count == 1)
    }
}

@Suite("Opening from the account sheet")
@MainActor
struct SheetOpeningTests {
    @Test("While the sheet is open the title waits; when it closes, it opens at the place")
    func queued() {
        let reader = ReadCall()
        let title = Title(
            identifier: TitleID(source: SourceID(provider: .komga, server: "comics.example"), id: "kai"),
            kind: .manga, name: "Möwen über dem Kai")
        reader.sheetAbove = true
        reader.open(title, at: .page(12, from: 80))
        #expect(reader.title == nil)
        #expect(reader.queued?.title == title)
        reader.sheetClosed()
        #expect(reader.title == title)
        #expect(reader.take(title.identifier)?.position == .page(12, from: 80))
        #expect(reader.queued == nil)
        // Without a sheet it opens at once.
        reader.title = nil
        reader.open(title)
        #expect(reader.title == title)
    }
}
