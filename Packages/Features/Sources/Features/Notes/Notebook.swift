import CloudSync
import CryptoKit
import Foundation
import Observation
import SourcesKit

/// The bookmarks and notes of one profile, across books, comics and audiobooks
/// (variants 2A + 2C).
///
/// **Where they live:** on the device in the profile's UserDefaults, and in the profile's
/// iCloud zone as one `Profileinstellung` per title (`lesezeichen.<hash>`, the entry as JSON
/// in `wert`). A record type of its own would need the schema deployed by hand before any
/// build could write it; the setting record exists in production already. A title whose last
/// bookmark goes away keeps an empty entry, so another device does not bring it back.
@MainActor
@Observable
final class Notebook {

    /// All bookmarks of one title, with what is needed to show them without the catalog.
    struct Entry: Codable, Hashable, Sendable {
        let title: TitleID
        var name: String
        var kind: Kind
        var marks: [Bookmark]
        var changed: Date

        enum CodingKeys: String, CodingKey, CaseIterable {
            case title = "titel"
            case name
            case kind = "art"
            case marks = "zeichen"
            case changed = "geaendert"
        }
    }

    private(set) var entries: [TitleID: Entry] = [:]
    private let persistence: UserDefaults
    private let cloud: ProfileZone?
    @ObservationIgnored private var observation: ObservationToken?

    static let storeKey = "notizbuch"
    static let recordPrefix = "lesezeichen."

    init(persistence: UserDefaults, cloud: ProfileZone? = nil) {
        self.persistence = persistence
        self.cloud = cloud
        if let data = persistence.data(forKey: Self.storeKey),
            let list = try? JSONDecoder().decode([Entry].self, from: data)
        {
            entries = Dictionary(list.map { ($0.title, $0) }) { a, b in a.changed >= b.changed ? a : b }
        }
        guard let cloud else { return }
        adopt(cloud.allRecords(ofType: CloudHub.settingType))
        observation = cloud.observe(CloudHub.settingType) { [weak self] records in self?.adopt(records) }
    }

    // MARK: - Reading

    /// A title's bookmarks in reading order.
    func marks(_ title: TitleID) -> [Bookmark] {
        (entries[title]?.marks ?? []).sorted { $0.order < $1.order }
    }

    /// Every bookmark, newest first - the notebook (2C).
    var all: [(entry: Entry, mark: Bookmark)] {
        entries.values.flatMap { e in e.marks.map { (e, $0) } }.sorted { $0.mark.created > $1.mark.created }
    }

    // MARK: - Writing

    /// A bookmark at the place, or away with the one already there ("the same place": same
    /// page, same second within ten, same book position within half a percent).
    @discardableResult
    func toggle(_ title: Title, at position: ReadingState.Position, label: String) -> Bookmark? {
        var entry =
            entries[title.identifier]
            ?? Entry(title: title.identifier, name: title.name, kind: title.kind, marks: [], changed: Date())
        if let i = entry.marks.firstIndex(where: { Self.samePlace($0.position, position) }) {
            entry.marks.remove(at: i)
            store(entry)
            return nil
        }
        let mark = Bookmark(position: position, label: label)
        entry.marks.append(mark)
        entry.name = title.name
        store(entry)
        return mark
    }

    func setNote(_ note: String, for id: UUID, in title: TitleID) {
        guard var entry = entries[title], let i = entry.marks.firstIndex(where: { $0.id == id }) else { return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.marks[i].note = text.isEmpty ? nil : text
        store(entry)
    }

    func remove(_ id: UUID, in title: TitleID) {
        guard var entry = entries[title] else { return }
        entry.marks.removeAll { $0.id == id }
        store(entry)
    }

    /// The closures for a reader showing `title`.
    func bridge(for title: Title) -> BookmarkBridge {
        let id = title.identifier
        return BookmarkBridge(
            list: { [weak self] in self?.marks(id) ?? [] },
            toggle: { [weak self] position, label in self?.toggle(title, at: position, label: label) },
            setNote: { [weak self] mark, note in self?.setNote(note, for: mark, in: id) },
            remove: { [weak self] mark in self?.remove(mark, in: id) })
    }

    static func samePlace(_ a: ReadingState.Position, _ b: ReadingState.Position) -> Bool {
        switch (a, b) {
        case (.page(let x, _), .page(let y, _)): x == y
        case (.second(let x, _), .second(let y, _)): abs(x - y) < 10
        case (.position(let c, let f), .position(let d, let g)): c == d || abs(f - g) < 0.005
        case (.fraction(let f), .fraction(let g)): abs(f - g) < 0.005
        default: false
        }
    }

    // MARK: - Storage

    private func store(_ entry: Entry) {
        var entry = entry
        entry.changed = Date()
        entries[entry.title] = entry
        persist()
        guard let cloud, let data = try? JSONEncoder().encode(entry), let text = String(data: data, encoding: .utf8)
        else { return }
        cloud.write(
            CloudRecord(
                type: CloudHub.settingType, name: Self.recordName(entry.title),
                fields: [CloudHub.valueField: .text(text)]))
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(Array(entries.values)) {
            persistence.set(data, forKey: Self.storeKey)
        }
    }

    /// What another device wrote: per title the younger entry wins.
    private func adopt(_ records: [CloudRecord]) {
        var changed = false
        for record in records where record.name.hasPrefix(Self.recordPrefix) {
            guard let text = record[CloudHub.valueField]?.text, let data = text.data(using: .utf8),
                let there = try? JSONDecoder().decode(Entry.self, from: data)
            else { continue }
            if let here = entries[there.title], here.changed >= there.changed { continue }
            entries[there.title] = there
            changed = true
        }
        if changed { persist() }
    }

    /// `lesezeichen.` and a digest of the title - record names stay short and plain ASCII
    /// whatever the server's identifiers look like.
    static func recordName(_ title: TitleID) -> String {
        let digest = SHA256.hash(data: Data(title.description.utf8))
        return recordPrefix + digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}
