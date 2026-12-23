import DesignSystem
import Library
import SourcesKit
import SwiftUI

/// "Read elsewhere up to p. 812 · Go there" — over an open reader or player when the app
/// comes back and another device has read further meanwhile.
///
/// **Why a hint and nothing more** (decided 23.12.): no sheet in the middle of reading, no silent
/// jump. Without a tap the reader stays where it is; the hint goes away by itself.
struct ElsewhereHint: ViewModifier {
    let identifier: TitleID
    /// Also ask once on appearing — for a player that was already loaded and opens without
    /// the usual decision.
    var checkOnAppear = false
    let go: (ReadingState) -> Void

    @Environment(LibraryService.self) private var inventory
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var there: ReadingState?
    @State private var away = false

    /// How long the hint stays without a tap.
    static let shown: Duration = .seconds(12)

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let there {
                    pill(there)
                        .padding(.bottom, 24)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Motion.soft(reduceMotion), value: there)
            .onChange(of: scene) { _, new in
                switch new {
                case .background: away = true
                case .active where away:
                    away = false
                    check()
                default: break
                }
            }
            .onAppear { if checkOnAppear { check() } }
            .task(id: there) {
                guard there != nil else { return }
                try? await Task.sleep(for: Self.shown)
                there = nil
            }
    }

    private func check() {
        Task { there = await inventory.furtherElsewhere(for: identifier) }
    }

    private func pill(_ state: ReadingState) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: Phrase.from("reader.elsewhere", Self.spot(state)))
                .font(.subheadline)
                .foregroundStyle(.white)
                .lineLimit(2)
            Button {
                there = nil
                Haptics.selection()
                go(state)
            } label: {
                Text(app: "reader.elsewhere.go")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            Button {
                there = nil
            } label: {
                Image(systemName: "xmark")
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(.white.opacity(0.8))
            .accessibilityLabel(Text(app: "action.close"))
        }
        .padding(.leading, 18)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .background(Color(white: 0.16), in: Capsule())
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
    }

    /// "p. 812/1440", "4 h 12 min", "65 %" — where the other device stands.
    static func spot(_ state: ReadingState) -> String {
        switch state.position {
        case .page(let n, let from): Phrase.from("progress.page.short", n, from)
        case .second(let s, _): Formats.duration(s, short: true)
        case .position, .fraction: Formats.percent(state.fraction)
        }
    }
}

extension View {
    func elsewhereHint(
        _ identifier: TitleID, checkOnAppear: Bool = false, go: @escaping (ReadingState) -> Void
    ) -> some View {
        modifier(ElsewhereHint(identifier: identifier, checkOnAppear: checkOnAppear, go: go))
    }
}
