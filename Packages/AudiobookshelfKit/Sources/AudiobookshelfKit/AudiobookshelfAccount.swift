import Foundation
import SourcesKit

/// A signed-in Audiobookshelf account: server, user, token pair.
///
/// From Audiobookshelf 3 `token` is an access token for an hour and `refreshToken` renews it
/// for 30 days (``AudiobookshelfTokenGuard``). Against a 2.x server, or for an account
/// stored before, `refreshToken` is `nil` and `token` is the old permanent token.
public struct AudiobookshelfAccount: Sendable, Codable, Hashable {
    public let server: URL
    public let userId: String
    public let username: String
    public var token: String
    public var refreshToken: String?
    public let mayFetch: Bool

    public init(
        server: URL, userId: String, username: String, token: String, refreshToken: String? = nil,
        mayFetch: Bool
    ) {
        self.server = server
        self.userId = userId
        self.username = username
        self.token = token
        self.refreshToken = refreshToken
        self.mayFetch = mayFetch
    }

    public var identifier: SourceID {
        SourceID(provider: .audiobookshelf, server: server.host() ?? server.absoluteString)
    }

    /// Series for everyone; keeping needs the `download` permission; Audiobookshelf has no
    /// stars. The saved list (one playlist per user) comes in stage 2 — until the kit
    /// writes it, it does not declare it.
    public var capabilities: Capabilities {
        var f: Capabilities = [.seriesList, .collections, .editCollections]
        if mayFetch { f.insert(.keep) }
        return f
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case server
        case userId = "nutzerId"
        case username = "benutzername"
        case token
        case refreshToken = "erneuerung"
        case mayFetch = "darfHolen"
    }
}
