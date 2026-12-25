import DesignSystem
import Library
import SourcesKit
import SwiftUI

/// The notebook (variant 2C): every bookmark and note of the profile in one place, across
/// books, comics and audiobooks - searchable, filtered by kind, a tap opens the title there.
/// For a quote whose book one no longer remembers.
struct NotebookView: View {
    @Environment(Notebook.self) private var notebook
    @Environment(LibraryService.self) private var inventory
    @Environment(ReadCall.self) private var reader
    @State private var query = ""
    @State private var filter: Filter = .all

    enum Filter: String, CaseIterable, Identifiable {
        case all = "alle", books = "buecher", comics = "comics", listening = "hoeren"
        var id: String { rawValue }

        var lookupKey: String {
            switch self {
            case .all: "notebook.all"
            case .books: "notebook.books"
            case .comics: "notebook.comics"
            case .listening: "notebook.listening"
            }
        }

        func admits(_ kind: Kind) -> Bool {
            switch self {
            case .all: true
            case .books: kind == .book
            case .comics: kind == .manga
            case .listening: kind.isAudible
            }
        }
    }

    var body: some View {
        let shown = NotebookView.filtered(notebook.all, filter: filter, query: query)
        List {
            Section {
                Picker(selection: $filter) {
                    ForEach(Filter.allCases) { f in Text(appKey: f.lookupKey).tag(f) }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            if shown.isEmpty {
                Text(app: notebook.all.isEmpty ? "notebook.empty" : "notebook.nothingFound")
                    .font(.subheadline)
                    .foregroundStyle(ColorTheme.muted.color)
            }
            ForEach(shown, id: \.mark.id) { item in
                row(item.entry, item.mark)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            notebook.remove(item.mark.id, in: item.entry.title)
                        } label: {
                            Label(app: "bookmarks.remove", systemImage: "trash")
                        }
                    }
            }
        }
        .paper()
        .searchable(text: $query, prompt: Text(app: "notebook.search"))
        .navigationTitle(Text(app: "notebook.title"))
        .toolbarTitleDisplayMode(.inline)
    }

    private func row(_ entry: Notebook.Entry, _ mark: Bookmark) -> some View {
        let title = inventory.title(entry.title)
        return Button {
            if let title { reader.open(title, at: mark.position) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                if let title {
                    Cover(title, width: 40)
                } else {
                    Image(systemName: "bookmark")
                        .frame(width: 40)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.name)
                        .font(Typography.name(.body))
                        .foregroundStyle(ColorTheme.typography.color)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Image(systemName: entry.kind.isAudible ? "play.circle" : "bookmark.fill")
                        Text(verbatim: mark.label)
                            .monospacedDigit()
                        Text(verbatim: mark.created.formatted(date: .abbreviated, time: .omitted))
                    }
                    .font(.footnote)
                    .foregroundStyle(ColorTheme.muted.color)
                    if let note = mark.note {
                        Text(verbatim: note)
                            .font(.subheadline)
                            .foregroundStyle(ColorTheme.typography.color)
                            .lineLimit(4)
                    }
                    if title == nil {
                        // Said instead of a tap that does nothing.
                        Label(app: "notebook.unavailable", systemImage: "icloud.slash")
                            .font(.caption)
                            .foregroundStyle(ColorTheme.muted.color)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // A title no catalog delivers any more (account gone) cannot open; its note stays readable
        // (not `disabled`: that would grey the note as well).
        .allowsHitTesting(title != nil)
    }

    /// Filter and search, apart from the view so it can be tested: the search looks at
    /// title, place and note, case and diacritics ignored.
    static func filtered(
        _ all: [(entry: Notebook.Entry, mark: Bookmark)], filter: Filter, query: String
    ) -> [(entry: Notebook.Entry, mark: Bookmark)] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return all.filter { item in
            guard filter.admits(item.entry.kind) else { return false }
            guard !q.isEmpty else { return true }
            return [item.entry.name, item.mark.label, item.mark.note ?? ""].contains {
                $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }
}
