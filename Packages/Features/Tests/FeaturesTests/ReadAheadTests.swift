import Foundation
import SourcesKit
import Testing

@testable import Features

/// The reading stock's arithmetic, with an invented series (no real works in tests).
@Suite("Lesevorrat")
@MainActor
struct ReadAheadTests {
    private let source = SourceID(provider: .komga, server: "comics.example")
    private var series: SeriesID { SeriesID(source: source, id: "nebelturm") }

    private func volume(_ n: Int, size: Int64? = 100) -> Title {
        Title(
            identifier: TitleID(source: source, id: "band-\(n)"), kind: .manga, name: "Nebelturm \(n)",
            series: SeriesReference(identifier: series, name: "Nebelturm", volume: Double(n)), size: size)
    }

    private var volumes: [Title] { (1...8).map { volume($0) } }

    @Test("The next unread volumes after the current one, without those already kept")
    func plan() {
        let kept: Set<String> = ["band-4"]
        let read: Set<String> = ["band-5"]
        let next = ReadAhead.plan(
            volumes: volumes, after: volumes[2].identifier, count: 3, have: { kept.contains($0.id) },
            read: { read.contains($0.id) })
        // Ahead of volume 3: 4 (kept), 6, 7 - volume 5 is read and does not count.
        #expect(next.map(\.identifier.id) == ["band-6", "band-7"])
    }

    @Test("At the last volume, or with a volume outside the series, nothing is planned")
    func planEnds() {
        #expect(
            ReadAhead.plan(volumes: volumes, after: volumes[7].identifier, count: 3, have: { _ in false }, read: { _ in false })
                .isEmpty)
        #expect(
            ReadAhead.plan(
                volumes: volumes, after: TitleID(source: source, id: "fremd"), count: 3, have: { _ in false },
                read: { _ in false }
            ).isEmpty)
    }

    @Test("The ceiling: in order, and a volume that does not fit ends the list")
    func fitting() {
        let list = [volume(1, size: 300), volume(2, size: 500), volume(3, size: 100)]
        #expect(ReadAhead.fitting(list, used: 150, ceiling: 1000).map(\.identifier.id) == ["band-1", "band-2"])
        #expect(ReadAhead.fitting(list, used: 900, ceiling: 1000).isEmpty)
    }

    @Test("Per series the volume read last, finished ones too, but not long-forgotten ones")
    func current() {
        let now = Date()
        let byID = Dictionary(uniqueKeysWithValues: volumes.map { ($0.identifier, $0) })
        let states: [TitleID: ReadingState] = [
            volumes[1].identifier: ReadingState(
                position: .page(10, from: 100), timestamp: now.addingTimeInterval(-3600)),
            volumes[2].identifier: ReadingState(
                position: .page(100, from: 100), timestamp: now.addingTimeInterval(-60), completed: true),
        ]
        #expect(ReadAhead.current(states, title: { byID[$0] }, now: now)[series]?.identifier.id == "band-3")
        let old: [TitleID: ReadingState] = [
            volumes[1].identifier: ReadingState(
                position: .page(10, from: 100), timestamp: now.addingTimeInterval(-40 * 24 * 3600))
        ]
        #expect(ReadAhead.current(old, title: { byID[$0] }, now: now).isEmpty)
    }
}
