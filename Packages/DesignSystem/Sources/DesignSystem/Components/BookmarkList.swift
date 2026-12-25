import SwiftUI

/// One row of a bookmark list - what the readers hand over, without their own types.
public struct BookmarkLine: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// "p. 812", "Chapter 4 · 12 %", "1:02:13".
    public let label: String
    public let note: String?

    public init(id: UUID, label: String, note: String?) {
        self.id = id
        self.label = label
        self.note = note
    }
}

/// The bookmarks of the open title (variant 2A, the overview): a tap goes there, a swipe
/// removes, "Note" writes or changes the note. The same in all three readers.
public struct BookmarkList: View {
    let lines: [BookmarkLine]
    let go: (UUID) -> Void
    let setNote: (UUID, String) -> Void
    let remove: (UUID) -> Void
    @State private var editing: BookmarkLine?
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    public init(
        lines: [BookmarkLine], go: @escaping (UUID) -> Void, setNote: @escaping (UUID, String) -> Void,
        remove: @escaping (UUID) -> Void
    ) {
        self.lines = lines
        self.go = go
        self.setNote = setNote
        self.remove = remove
    }

    public var body: some View {
        NavigationStack {
            List {
                if lines.isEmpty {
                    Text(app: "bookmarks.empty")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(lines) { line in
                    Button {
                        go(line.id)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(line.label, systemImage: "bookmark.fill")
                                .font(.body.monospacedDigit())
                            if let note = line.note {
                                Text(verbatim: note)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // The same two actions by long press: a swipe is not obvious to everyone.
                    .contextMenu {
                        Button {
                            text = line.note ?? ""
                            editing = line
                        } label: {
                            Label(app: "bookmarks.note", systemImage: "square.and.pencil")
                        }
                        Button(role: .destructive) {
                            remove(line.id)
                        } label: {
                            Label(app: "bookmarks.remove", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            remove(line.id)
                        } label: {
                            Label(app: "bookmarks.remove", systemImage: "trash")
                        }
                        Button {
                            text = line.note ?? ""
                            editing = line
                        } label: {
                            Label(app: "bookmarks.note", systemImage: "square.and.pencil")
                        }
                    }
                }
            }
            .navigationTitle(Text(app: "bookmarks.title"))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(app: "action.done")
                    }
                }
            }
            .noteAlert(
                isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), text: $text
            ) {
                if let editing { setNote(editing.id, text) }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension View {
    /// "Note" with a text field - after setting a bookmark and in the list.
    public func noteAlert(isPresented: Binding<Bool>, text: Binding<String>, save: @escaping () -> Void)
        -> some View
    {
        alert(Text(app: "bookmarks.note"), isPresented: isPresented) {
            TextField(text: text, axis: .vertical) { Text(app: "bookmarks.note.placeholder") }
            Button {
                save()
            } label: {
                Text(app: "action.ok")
            }
            Button(role: .cancel) {
            } label: {
                Text(app: "action.cancel")
            }
        }
    }
}
