import Bedrock
import Foundation
import Library
import NetworkLocation
import Observation
import OfflineStore
import PerformanceDiagnostics
import SourcesKit

/// The reading stock rule (variant 3B): keep the next volumes of the series being read on
/// the device, within a storage ceiling. Per device, like the offline store itself.
@MainActor
@Observable
final class AheadSettings {
    static let shared = AheadSettings()

    var active: Bool { didSet { store.set(active, forKey: Self.prefix + "aktiv") } }
    /// How many unread volumes after the current one should lie ready.
    var volumes: Int { didSet { store.set(volumes, forKey: Self.prefix + "baende") } }
    var wifiOnly: Bool { didSet { store.set(wifiOnly, forKey: Self.prefix + "nurWlan") } }
    /// The ceiling for everything kept, in GB - the rule stops before it.
    var ceiling: Double { didSet { store.set(ceiling, forKey: Self.prefix + "deckel") } }
    /// Volumes the rule kept go again once read.
    var releaseRead: Bool { didSet { store.set(releaseRead, forKey: Self.prefix + "freigeben") } }
    /// Series the rule leaves alone (their identifiers).
    var excluded: Set<String> { didSet { store.set(Array(excluded), forKey: Self.prefix + "ausnahmen") } }
    /// What the rule itself kept - only these does it release again.
    var automatic: Set<String> { didSet { store.set(Array(automatic), forKey: Self.prefix + "automatisch") } }
    /// "Not now" at the volume end in a row; from two on the sheet stops asking.
    var declines: Int { didSet { store.set(declines, forKey: Self.prefix + "abgelehnt") } }

    static let prefix = "vorrat."
    static let volumeChoices = 1...5
    static let ceilingChoices: [Double] = [2, 5, 10, 20, 50]
    /// After this many "Not now" the volume end no longer offers.
    static let quietAfter = 2
    private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        active = store.bool(forKey: Self.prefix + "aktiv")
        volumes = store.object(forKey: Self.prefix + "baende") as? Int ?? 2
        wifiOnly = store.object(forKey: Self.prefix + "nurWlan") as? Bool ?? true
        ceiling = store.object(forKey: Self.prefix + "deckel") as? Double ?? 5
        releaseRead = store.object(forKey: Self.prefix + "freigeben") as? Bool ?? true
        excluded = Set(store.stringArray(forKey: Self.prefix + "ausnahmen") ?? [])
        automatic = Set(store.stringArray(forKey: Self.prefix + "automatisch") ?? [])
        declines = store.integer(forKey: Self.prefix + "abgelehnt")
    }
}

/// Plans and keeps the reading stock - the rule (3B) and the offer at the volume end (3C).
@MainActor
struct ReadAhead {
    let inventory: LibraryService
    let stock: StockService
    let network: NetworkWatch
    let transport: @Sendable (Provider) -> any Transport
    var settings: AheadSettings = .shared

    /// How many volumes the volume end offers.
    static let offered = 3
    /// A series counts as being read while its last state is younger than this.
    static let readingWithin: TimeInterval = 30 * 24 * 3600

    // MARK: - Planning (pure)

    /// The volumes still to fetch: of the next `count` unread volumes after `current`, those
    /// not on the device yet.
    static func plan(
        volumes: [Title], after current: TitleID, count: Int, have: (TitleID) -> Bool, read: (TitleID) -> Bool
    ) -> [Title] {
        guard let i = volumes.firstIndex(where: { $0.identifier == current }) else { return [] }
        let ahead = volumes[(i + 1)...].filter { !read($0.identifier) }.prefix(count)
        return ahead.filter { !have($0.identifier) }
    }

    /// As many as fit under the ceiling, in order - a volume that does not fit ends the list,
    /// so no later one jumps the queue.
    static func fitting(_ titles: [Title], used: Int64, ceiling: Int64) -> [Title] {
        var sum = used
        var out: [Title] = []
        for t in titles {
            sum += t.size ?? 0
            guard sum <= ceiling else { break }
            out.append(t)
        }
        return out
    }

    /// Per series the volume read last: started, or finished within ``readingWithin``.
    static func current(_ states: [TitleID: ReadingState], title: (TitleID) -> Title?, now: Date = Date())
        -> [SeriesID: Title]
    {
        var latest: [SeriesID: (Title, Date)] = [:]
        for (identifier, state) in states where state.started || state.completed {
            guard now.timeIntervalSince(state.timestamp) < readingWithin, let t = title(identifier),
                let series = t.series?.identifier, !t.kind.isAudible
            else { continue }
            if let known = latest[series], known.1 >= state.timestamp { continue }
            latest[series] = (t, state.timestamp)
        }
        return latest.mapValues(\.0)
    }

    // MARK: - Doing

    private var later: Bool { settings.wifiOnly && network.reported && !network.route.largeAmountsAcceptable }

    private func have(_ identifier: TitleID) -> Bool { stock.entry(identifier) != nil }
    private func read(_ identifier: TitleID) -> Bool { inventory.readingState(identifier)?.completed == true }

    /// The offer for the volume end of `title`; `nil` while the rule is on (it keeps ahead
    /// itself), after two "Not now", or when nothing is left to fetch.
    func offer(for title: Title) -> AheadOffer? {
        guard !settings.active, settings.declines < AheadSettings.quietAfter,
            let series = title.series?.identifier, let source = inventory.source(title.identifier.source)
        else { return nil }
        let next = Self.plan(
            volumes: inventory.volumes(series), after: title.identifier, count: Self.offered, have: have,
            read: { identifier in identifier != title.identifier && read(identifier) })
        guard !next.isEmpty else { return nil }
        let stock = stock
        let transport = transport(title.identifier.source.provider)
        let settings = settings
        let wait = later
        return AheadOffer(
            count: next.count, bytes: next.reduce(0) { $0 + ($1.size ?? 0) }, waitsForWiFi: wait,
            accept: {
                settings.declines = 0
                for volume in next {
                    if wait { stock.keepLater(volume) } else { stock.requestKeep(volume, source: source, transport: transport) }
                }
            },
            decline: { settings.declines += 1 })
    }

    /// The rule: for every series being read, keep the next volumes within the ceiling;
    /// release volumes it kept itself once read. Cheap when off.
    func run() {
        guard settings.active else { return }
        let shelf = inventory.shelf
        if settings.releaseRead {
            for identifier in stock.completed
            where settings.automatic.contains(identifier.description) && read(identifier) {
                stock.release(identifier)
                settings.automatic.remove(identifier.description)
            }
        }
        let ceiling = Int64(settings.ceiling * Double(1 << 30))
        var used = stock.sum
        for (series, current) in Self.current(shelf.readingStates, title: { inventory.title($0) })
        where !settings.excluded.contains(series.description) {
            guard let source = inventory.source(current.identifier.source) else { continue }
            let wanted = Self.plan(
                volumes: inventory.volumes(series), after: current.identifier, count: settings.volumes,
                have: have, read: read)
            let chosen = Self.fitting(wanted, used: used, ceiling: ceiling)
            for volume in chosen {
                used += volume.size ?? 0
                settings.automatic.insert(volume.identifier.description)
                if later {
                    stock.keepLater(volume)
                } else {
                    stock.requestKeep(volume, source: source, transport: transport(volume.identifier.source.provider))
                }
            }
            if !chosen.isEmpty {
                Diagnostics.step("Reading stock: \(chosen.count) volumes of \(series)", since: nil, area: "Stock")
            }
        }
    }

    /// The series the rule looks after now - for the exceptions list.
    func series() -> [(id: SeriesID, name: String)] {
        Self.current(inventory.shelf.readingStates, title: { inventory.title($0) })
            .compactMap { id, title in title.series.map { (id, $0.name) } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
