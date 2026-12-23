import DesignSystem
import Library
import NetworkLocation
import OfflineStore
import SwiftUI

/// Storage › Reading stock (variant 3B): one rule for all series instead of a choice per
/// series - how many volumes ahead, only on Wi-Fi, up to which ceiling, and which series
/// are left out.
struct ReadAheadView: View {
    @Environment(LibraryService.self) private var inventory
    @Environment(StockService.self) private var stock
    @Environment(NetworkWatch.self) private var network
    @Environment(\.imageTransport) private var transport
    @Bindable private var settings = AheadSettings.shared

    private var planner: ReadAhead {
        ReadAhead(inventory: inventory, stock: stock, network: network, transport: transport)
    }

    var body: some View {
        List {
            Section {
                Toggle(isOn: $settings.active) { Text(app: "ahead.active") }
            } footer: {
                Text(app: "ahead.active.text")
            }
            if settings.active {
                Section {
                    Stepper(value: $settings.volumes, in: AheadSettings.volumeChoices) {
                        Text(verbatim: Phrase.from("ahead.volumes", settings.volumes))
                    }
                    Toggle(isOn: $settings.wifiOnly) { Text(app: "ahead.wifiOnly") }
                    Picker(selection: $settings.ceiling) {
                        ForEach(AheadSettings.ceilingChoices, id: \.self) { gb in
                            Text(verbatim: gb.formatted(.number.precision(.fractionLength(0))) + " GB").tag(gb)
                        }
                    } label: {
                        Text(app: "ahead.ceiling")
                    }
                    Toggle(isOn: $settings.releaseRead) { Text(app: "ahead.releaseRead") }
                } footer: {
                    Text(
                        verbatim: Phrase.from(
                            "ahead.used", Formats.bytes(stock.sum),
                            settings.ceiling.formatted(.number.precision(.fractionLength(0))) + " GB"))
                }
                let series = planner.series()
                Section {
                    if series.isEmpty {
                        Text(app: "ahead.series.empty")
                            .font(.subheadline)
                            .foregroundStyle(ColorTheme.muted.color)
                    }
                    ForEach(series, id: \.id) { entry in
                        Toggle(
                            isOn: Binding(
                                get: { !settings.excluded.contains(entry.id.description) },
                                set: { on in
                                    if on {
                                        settings.excluded.remove(entry.id.description)
                                    } else {
                                        settings.excluded.insert(entry.id.description)
                                    }
                                })
                        ) {
                            Text(verbatim: entry.name)
                        }
                    }
                } header: {
                    Text(app: "ahead.series")
                } footer: {
                    Text(app: "ahead.series.text")
                }
            }
        }
        .paper()
        .navigationTitle(Text(app: "ahead.title"))
        .toolbarTitleDisplayMode(.inline)
        // Switched on or widened: keep ahead right away, not only at the next return to the app.
        .onChange(of: settings.active) { planner.run() }
        .onChange(of: settings.volumes) { planner.run() }
        .onChange(of: settings.ceiling) { planner.run() }
        .onChange(of: settings.excluded) { planner.run() }
    }
}

/// The row in Storage: "Reading stock · On, 2 volumes" / "Off".
struct ReadAheadRow: View {
    @Bindable private var settings = AheadSettings.shared

    var body: some View {
        NavigationLink {
            ReadAheadView()
        } label: {
            LabeledContent {
                Text(
                    verbatim: settings.active
                        ? Phrase.from("ahead.volumes", settings.volumes) : String(localized: "ahead.off", bundle: .main))
            } label: {
                Text(app: "ahead.title")
            }
        }
    }
}
