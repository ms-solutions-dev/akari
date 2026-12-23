/// "Load the next 3 volumes? 1.1 GB" - what the volume end offers to keep ahead. Built by
/// the app (it knows series and offline store), shown by the readers, which know neither.
public struct AheadOffer: Sendable {
    /// How many volumes would be kept.
    public let count: Int
    /// Their size together; 0 when the server reports none.
    public let bytes: Int64
    /// On mobile data the downloads wait for Wi-Fi - the sheet says so.
    public let waitsForWiFi: Bool
    public let accept: @MainActor @Sendable () -> Void
    public let decline: @MainActor @Sendable () -> Void

    public init(
        count: Int, bytes: Int64, waitsForWiFi: Bool, accept: @escaping @MainActor @Sendable () -> Void,
        decline: @escaping @MainActor @Sendable () -> Void
    ) {
        self.count = count
        self.bytes = bytes
        self.waitsForWiFi = waitsForWiFi
        self.accept = accept
        self.decline = decline
    }
}
