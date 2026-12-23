import Foundation

/// A place in a title worth coming back to, with or without a note (variant 2A).
public struct Bookmark: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    public let position: ReadingState.Position
    /// What the place is called in lists: "p. 812", "Chapter 4 · 12 %", "1:02:13".
    public let label: String
    public var note: String?
    public let created: Date

    public init(
        id: UUID = UUID(), position: ReadingState.Position, label: String, note: String? = nil,
        created: Date = Date()
    ) {
        self.id = id
        self.position = position
        self.label = label
        self.note = note
        self.created = created
    }

    /// The page for comics, the second for audiobooks, the fraction for books - to sort and
    /// to recognise "already marked here".
    public var order: Double {
        switch position {
        case .page(let n, _): Double(n)
        case .second(let s, _): s
        case .position(_, let fraction): fraction
        case .fraction(let f): f
        }
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id = "kennung"
        case position = "stelle"
        case label = "bezeichnung"
        case note = "notiz"
        case created = "angelegt"
    }
}

/// What a reader may do with the bookmarks of the title it shows. Built by the app, which
/// keeps them (per profile, synced through iCloud); the readers know only these closures.
public struct BookmarkBridge: Sendable {
    /// The title's bookmarks, in reading order. Read inside `body`, so a change redraws.
    public let list: @MainActor @Sendable () -> [Bookmark]
    /// Sets a bookmark, or removes the one already there; returns the new one or `nil`.
    public let toggle: @MainActor @Sendable (_ position: ReadingState.Position, _ label: String) -> Bookmark?
    public let setNote: @MainActor @Sendable (_ id: UUID, _ note: String) -> Void
    public let remove: @MainActor @Sendable (_ id: UUID) -> Void

    public init(
        list: @escaping @MainActor @Sendable () -> [Bookmark],
        toggle: @escaping @MainActor @Sendable (ReadingState.Position, String) -> Bookmark?,
        setNote: @escaping @MainActor @Sendable (UUID, String) -> Void,
        remove: @escaping @MainActor @Sendable (UUID) -> Void
    ) {
        self.list = list
        self.toggle = toggle
        self.setNote = setNote
        self.remove = remove
    }
}
