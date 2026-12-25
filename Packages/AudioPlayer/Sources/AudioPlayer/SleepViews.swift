import DesignSystem
import SwiftUI

/// The sleep timer as a sheet (variant 4B): end of chapter first - the natural place to
/// stop - with how long that still is, then minutes, then fading and shaking.
struct SleepSheet: View {
    let player: Player
    /// After a choice: on to the night view.
    let chosen: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    private static let minutes = [5, 10, 15, 30, 45, 60]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        choose(.chapterEnd)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app: "player.chapterEnd")
                                    .font(.body.weight(.semibold))
                                if let left = chapterLeft {
                                    Text(verbatim: Wording.phrase("player.remaining", PlayRules.clock(left)))
                                        .font(.footnote.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if player.sleep == .chapterEnd { Image(systemName: "checkmark") }
                        }
                    }
                }
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(Self.minutes, id: \.self) { n in
                            Button {
                                choose(.minutes(n))
                            } label: {
                                Text(verbatim: Wording.phrase("player.minutes", n))
                                    .font(.body.monospacedDigit().weight(.medium))
                                    .frame(maxWidth: .infinity, minHeight: TapTarget.atLeast)
                                    .background(
                                        player.sleep == .minutes(n)
                                            ? theme.accent.color.opacity(0.25) : Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Toggle(isOn: Bindable(player.presets).fade) { Text(app: "player.sleep.fade") }
                    Toggle(isOn: Bindable(player.presets).shake) { Text(app: "player.sleep.shake") }
                } footer: {
                    Text(app: "player.sleep.hint")
                }
                if player.sleep != nil {
                    Section {
                        Button(role: .destructive) {
                            player.set(sleep: nil)
                            dismiss()
                        } label: {
                            Text(app: "player.sleepOff")
                        }
                    }
                }
            }
            .tint(theme.accent.color)
            .navigationTitle(Text(app: "player.sleep"))
            .navigationBarTitleDisplayModeInline()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(app: "action.done")
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Listening time to the end of the current chapter, at the current speed.
    private var chapterLeft: TimeInterval? {
        guard let chapter = player.chapter else { return nil }
        return max(chapter.end - player.time, 0) / max(player.tempo, 0.1)
    }

    private func choose(_ timer: SleepTimer) {
        Haptics.selection()
        player.set(sleep: timer)
        dismiss()
        chosen()
    }
}

/// The night view (variant 4C): while the timer runs, black, the time left large, two
/// buttons a sleepy thumb cannot miss. Nothing else lights up.
struct NightView: View {
    let player: Player
    let close: () -> Void
    /// "Change timer": back to the sheet with the durations.
    var change: (() -> Void)? = nil
    @State private var clock = Date()

    /// Dim red-grey: readable in the dark without waking anyone.
    private static let ink = Color(red: 0.72, green: 0.42, blue: 0.38)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 28) {
                HStack {
                    Button(action: close) {
                        Image(systemName: "chevron.down")
                            .font(.title3.weight(.semibold))
                            .frame(width: TapTarget.atLeast, height: TapTarget.atLeast)
                    }
                    .accessibilityLabel(Text(app: "action.close"))
                    Spacer()
                }
                Spacer()
                Image(systemName: "moon.fill")
                    .font(.title)
                Text(verbatim: PlayRules.clock(player.sleepRemaining(now: clock) ?? 0))
                    .font(.system(size: 72, weight: .light, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text(app: player.sleep == .chapterEnd ? "player.night.chapter" : "player.night.left")
                    .font(.callout)
                Spacer()
                HStack(spacing: 16) {
                    Button {
                        player.extendSleep()
                        Haptics.selection()
                    } label: {
                        Text(app: player.sleep == .chapterEnd ? "player.night.oneChapter" : "player.night.tenMinutes")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 88)
                            .background(Self.ink.opacity(0.18), in: RoundedRectangle(cornerRadius: 24))
                    }
                    Button {
                        player.set(sleep: nil)
                        close()
                    } label: {
                        Text(app: "player.night.off")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 88)
                            .background(Self.ink.opacity(0.18), in: RoundedRectangle(cornerRadius: 24))
                    }
                }
                .buttonStyle(.plain)
                if let change {
                    Button(action: change) {
                        Text(app: "player.night.change")
                            .font(.callout.weight(.semibold))
                            .frame(minHeight: TapTarget.atLeast)
                    }
                }
            }
            .padding(24)
            .foregroundStyle(Self.ink)
        }
        .preferredColorScheme(.dark)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                clock = Date()
            }
        }
        // Timer done (or switched off elsewhere): back to the player.
        .onChange(of: player.sleep) { _, now in if now == nil { close() } }
    }
}

extension View {
    fileprivate func navigationBarTitleDisplayModeInline() -> some View {
        #if os(iOS)
            navigationBarTitleDisplayMode(.inline)
        #else
            self
        #endif
    }
}
