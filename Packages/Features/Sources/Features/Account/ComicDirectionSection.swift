import ComicReader
import DesignSystem
import SourcesKit
import SwiftUI

/// The default reading direction for comics whose series has no choice and whose server sets
/// none. Webtoons are recognised by their page shape anyway (``ReadingDefaults/looksLikeWebtoon(_:)``);
/// this decides between right-to-left (manga) and left-to-right (Western comics) for the rest.
/// Lives in `UserDefaults.standard`, where the comic reader reads it.
struct ComicDirectionSection: View {
    @AppStorage(ReadingDefaults.defaultDirectionKey, store: .standard) private var stored =
        ReadingDirection.rightToLeft.rawValue

    var body: some View {
        Section {
            Picker(selection: $stored) {
                Text(app: "reader.direction.rtl").tag(ReadingDirection.rightToLeft.rawValue)
                Text(app: "reader.direction.ltr").tag(ReadingDirection.leftToRight.rawValue)
                Text(app: "reader.direction.vertical").tag(ReadingDirection.vertical.rawValue)
            } label: {
                Text(app: "settings.comicDirection")
            }
        } footer: {
            Text(app: "settings.comicDirection.footer")
        }
    }
}
