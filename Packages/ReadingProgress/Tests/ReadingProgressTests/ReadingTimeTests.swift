import Foundation
import SourcesKit
import Testing

@testable import ReadingProgress

@Suite("Reading time")
struct ReadingTimeTests {
    let identifier = TitleID(source: SourceID(provider: .komga, server: "comics.example"), id: "1")
    let start = Date(timeIntervalSince1970: 1_789_600_000)

    @Test("Comic: page turning does not count, reading does, a pause ends the session")
    func comic() {
        var z = ReadingTimeCounter(identifier: identifier, kind: .manga)
        var t = start
        // Page turning: ten pages at one second each is not reading.
        for n in 1...10 {
            if n > 1 { t += 1 }
            z.report(.page(n, from: 200), now: t)
        }
        #expect(z.ongoing == nil)
        // Reading: 20 pages at 40 s each.
        for n in 11...30 {
            t += 40
            #expect(z.report(.page(n, from: 200), now: t) == nil)
        }
        let s = try! #require(z.ongoing as ReadingSession?)
        #expect(s.readingTime == 800)
        #expect(s.pages == 20)
        #expect(abs(s.fraction - 0.1) < 0.001, "page 10 to 30 of 200")
        // A 20-minute pause, then on: the old session comes back, a new one begins.
        t += 20 * 60
        let done = z.report(.page(31, from: 200), now: t)
        #expect(done?.readingTime == 800)
        #expect(z.ongoing == nil)
        t += 60
        z.report(.page(32, from: 200), now: t, completed: true)
        let remainder = z.finish()
        #expect(remainder?.readingTime == 60 && remainder?.completed == true)
        #expect(z.finish() == nil)
    }

    @Test("Webtoon strip: slices every 2.5 s are reading; a jump and fast scrolling are not")
    func strip() throws {
        var z = ReadingTimeCounter(identifier: identifier, kind: .manga)
        z.strip = true
        var t = start
        for n in 1...300 {
            if n > 1 { t += 2.5 }
            z.report(.page(n, from: 1440), now: t)
        }
        let s = try #require(z.ongoing)
        #expect(s.readingTime == 747.5)
        #expect(s.pages == 299)
        // The scrubber: page 300 to 900 in one report adds neither time nor pages.
        t += 3
        z.report(.page(900, from: 1440), now: t)
        // Flicking past: 40 slices at 0.1 s each.
        for n in 901...940 {
            t += 0.1
            z.report(.page(n, from: 1440), now: t)
        }
        #expect(z.ongoing?.readingTime == 747.5)
        #expect(z.ongoing?.pages == 299)
        // The same rhythm in paged mode counts too now (2 s and up is reading).
        var paged = ReadingTimeCounter(identifier: identifier, kind: .manga)
        t = start
        for n in 1...30 {
            if n > 1 { t += 2.5 }
            paged.report(.page(n, from: 200), now: t)
        }
        #expect(paged.ongoing?.readingTime == 72.5)
    }

    @Test("The opening page and the last page count as well")
    func firstAndLastPage() {
        var z = ReadingTimeCounter(identifier: identifier, kind: .manga)
        z.begin(.page(1, from: 50), now: start)
        z.report(.page(2, from: 50), now: start + 40)
        let s = z.finish(now: start + 70)
        #expect(s?.readingTime == 70)
        #expect(s?.startTime == start)
        // A long pause before closing is not reading.
        var paused = ReadingTimeCounter(identifier: identifier, kind: .manga)
        paused.begin(.page(1, from: 50), now: start)
        paused.report(.page(2, from: 50), now: start + 40)
        #expect(paused.finish(now: start + 40 + 3600)?.readingTime == 40)
    }

    @Test("A session over midnight belongs to both days")
    func overMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let evening = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 23, minute: 30)))
        let session = ReadingSession(
            identifier: identifier, kind: .manga, startTime: evening, end: evening + 3600, readingTime: 3000)
        let parts = session.days(calendar: calendar)
        #expect(parts.count == 2)
        #expect(abs(parts[0].share - 0.5) < 0.0001)
        let now = evening + 2 * 3600
        let week = ReadingStatistics([session], period: .week, now: now, calendar: calendar)
        let byDay = week.days.suffix(2).map(\.readingTime)
        #expect(byDay == [1500, 1500])
        #expect(week.series == 2)
    }

    @Test("Under 30 seconds is no session; the book counts in fractions; the audiobook counts the gap")
    func thresholds() {
        var z = ReadingTimeCounter(identifier: identifier, kind: .manga)
        z.report(.page(1, from: 100), now: start)
        z.report(.page(2, from: 100), now: start + 20)
        #expect(z.finish() == nil, "20 s is too little")

        var b = ReadingTimeCounter(identifier: identifier, kind: .book)
        b.report(.position(cfi: "a", fraction: 0.10), now: start)
        b.report(.position(cfi: "b", fraction: 0.12), now: start + 15)
        b.report(.position(cfi: "c", fraction: 0.14), now: start + 15 + 90)
        b.report(.position(cfi: "d", fraction: 0.16), now: start + 15 + 90 + 90)
        let closed = b.finish()
        let book = try! #require(closed)
        #expect(book.readingTime == 180, "15 s was page turning")
        #expect(abs(book.fraction - 0.04) < 0.0001)
        #expect(book.pages == 0)

        var h = ReadingTimeCounter(identifier: identifier, kind: .audiobook)
        var t = start
        for i in 0..<20 {
            h.report(.second(Double(i) * 15, from: 36_000), now: t)
            t += 15
        }
        #expect(h.ongoing?.readingTime == 285, "19 gaps of 15 s")
        t += 60 * 60
        let earlier = h.report(.second(9_000, from: 36_000), now: t)
        #expect(earlier?.readingTime == 285, "an hour's pause ends the session, the jump does not count")
    }

    @Test("The log: add, replace, cap, read from disk")
    @MainActor
    func log() throws {
        let file = FileManager.default.temporaryDirectory.appending(
            path: "lesezeit-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let log = ReadingTimeLog(file: file)
        var s = ReadingSession(
            identifier: identifier, kind: .book, startTime: start, end: start + 100, readingTime: 100)
        log.save(s)
        s.readingTime = 400
        log.save(s)
        #expect(log.sessions.count == 1 && log.sessions[0].readingTime == 400)
        let reopened = ReadingTimeLog(file: file)
        #expect(reopened.sessions == log.sessions)
        reopened.erase()
        #expect(ReadingTimeLog(file: file).sessions.isEmpty)
        // The cap, in memory only: 5,000 writes to disk take a minute.
        let many = ReadingTimeLog(file: nil)
        for i in 0..<(ReadingTimeLog.limit + 10) {
            many.save(
                ReadingSession(
                    identifier: identifier, kind: .manga, startTime: start, end: start + Double(i),
                    readingTime: 1))
        }
        #expect(many.sessions.count == ReadingTimeLog.limit)
        #expect(many.sessions.first?.end == start + 10, "the oldest drop")
    }

    @Test("The statistics: week with gapless days, per kind, streak up to yesterday")
    func statistics() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = calendar.startOfDay(for: start)
        let now = today + 12 * 3600
        func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: today)! + 20 * 3600 }
        let other = TitleID(source: identifier.source, id: "2")
        let sessions = [
            ReadingSession(
                identifier: identifier, kind: .manga, startTime: day(1) - 600, end: day(1), readingTime: 600,
                pages: 30),
            ReadingSession(
                identifier: other, kind: .book, startTime: day(2) - 900, end: day(2), readingTime: 900,
                completed: true),
            ReadingSession(
                identifier: other, kind: .book, startTime: day(3) - 300, end: day(3), readingTime: 300),
            ReadingSession(
                identifier: identifier, kind: .audiobook, startTime: day(10) - 3600, end: day(10),
                readingTime: 3600),
        ]
        let week = ReadingStatistics(sessions, period: .week, now: now, calendar: calendar)
        #expect(week.readingTime == 1800)
        #expect(week.perKind == [.manga: 600, .book: 1200])
        #expect(week.pages == 30)
        #expect(week.completed == 1)
        #expect(week.days.count == 7)
        #expect(week.days.last?.readingTime == 0, "nothing yet today")
        #expect(week.days[5].readingTime == 600, "yesterday the manga")
        #expect(week.series == 3, "yesterday and the two days before; today does not count against it yet")
        #expect(week.longest == 900)
        let total = ReadingStatistics(sessions, period: .total, now: now, calendar: calendar)
        #expect(total.readingTime == 5400 && total.days.count == 11)
        #expect(total.title.count == 2)
    }
}
