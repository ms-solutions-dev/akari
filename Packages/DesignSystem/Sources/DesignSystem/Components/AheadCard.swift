import SwiftUI

/// "Load the next 3 volumes? 1.1 GB · on Wi-Fi" at the end of a volume (variant 3C) -
/// on black, for the comic and the book end sheets alike.
public struct AheadCard: View {
    let question: String
    let details: String
    let load: () -> Void
    let notNow: () -> Void
    /// White on the comic's black, the theme's text color on the book's paper.
    let ink: Color

    public init(
        question: String, details: String, ink: Color = .white, load: @escaping () -> Void,
        notNow: @escaping () -> Void
    ) {
        self.ink = ink
        self.question = question
        self.details = details
        self.load = load
        self.notNow = notNow
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: question)
                .font(.subheadline.weight(.semibold))
            if !details.isEmpty {
                Text(verbatim: details)
                    .font(.caption)
                    .opacity(0.7)
            }
            HStack(spacing: 10) {
                Button {
                    Haptics.success()
                    load()
                } label: {
                    Text(app: "reader.ahead.load")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(ink.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                }
                Button(action: notNow) {
                    Text(app: "reader.ahead.notNow")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(ink)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }
}
