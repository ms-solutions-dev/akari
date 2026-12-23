import Bedrock
import Foundation
import SourcesKit
import Synchronization

/// Audiobookshelf 3 tokens: an access token for an hour and a refresh token for 30 days.
///
/// **Why:** from 3.0 the server no longer accepts the permanent token that `POST /login` used
/// to return (`TokenManager.isBearerAccessTokenPayload` wants `type == "access"` and `exp`) —
/// device report 23.12., the day after Watchtower pulled 3.0.1: every fetch 401. Signing in
/// with `x-return-tokens: true` returns the pair, `POST /auth/refresh` with `x-refresh-token`
/// renews it. The server still takes the rotated refresh token for ten minutes, so a lost
/// answer does not sign the account out at once.
///
/// An account from before (only `token`, no refresh token) keeps working against a 2.x server
/// and on a 3.x server ends up signed out — one new sign-in, then the pair.
actor AudiobookshelfTokenGuard {
    private var token: String
    private var refreshToken: String?
    private var ongoing: Task<String, Error>?
    /// The refresh token the server refused — not sent again until a new sign-in.
    private var rejected: String?
    private let fetcher: ServerFetch
    private let changed: @Sendable (String, String) async -> Void
    let mirror: Mutex<String>

    /// Refresh a little before the hour is up, so that the header lines handed out
    /// synchronously (covers, the player) do not carry a token that is about to expire.
    static let margin: TimeInterval = 10 * 60

    init(
        token: String, refreshToken: String?, fetcher: ServerFetch,
        changed: @escaping @Sendable (String, String) async -> Void
    ) {
        self.token = token
        // Empty: refused in an earlier run - nothing to renew with until the next sign-in.
        self.refreshToken = refreshToken?.isEmpty == false ? refreshToken : nil
        self.fetcher = fetcher
        self.changed = changed
        self.mirror = Mutex(token)
    }

    /// The token to send — renewed first when it runs out within ``margin``.
    func current() async throws -> String {
        guard let expiry = Self.expiry(of: token), expiry.timeIntervalSinceNow < Self.margin,
            refreshToken != nil, refreshToken != rejected
        else { return token }
        do {
            return try await renew()
        } catch let failure as SourceError where !failure.isSignedOut && expiry > Date() {
            // Renewing early failed (no network for a moment): the old one still holds.
            return token
        }
    }

    /// After a 401 with `used`: a renewed token, or `nil` where there is nothing to renew
    /// with (old permanent token, refused refresh token) — then the 401 stands.
    func afterRejection(of used: String) async throws -> String? {
        if used != token { return token }  // someone else renewed in the meantime
        guard let refreshToken, refreshToken != rejected else { return nil }
        return try await renew()
    }

    private func renew() async throws -> String {
        if let ongoing { return try await ongoing.value }
        guard let old = refreshToken else { throw SourceError.signedOut(fetcher.source) }
        let task = Task { [fetcher, changed] () -> (String, String) in
            let time = await MainActor.run { BackgroundTime("Audiobookshelf refresh") }
            defer { Task { @MainActor in time.end() } }
            let answer = try await fetcher.json(
                AudiobookshelfResponses.SignInResponse.self,
                fetcher.request(
                    "auth/refresh", method: "POST",
                    headerLines: ["x-refresh-token": old, "x-return-tokens": "true"]))
            guard let access = answer.user.accessToken, !access.isEmpty else {
                throw SourceError.unreadable(fetcher.source, "refresh without access token")
            }
            let next = answer.user.refreshToken ?? old
            // Into the keychain before anyone uses it.
            await changed(access, next)
            return (access, next)
        }
        let waiting = Task { try await task.value.0 }
        ongoing = waiting
        defer { ongoing = nil }
        do {
            let (access, next) = try await task.value
            token = access
            refreshToken = next
            mirror.withLock { $0 = access }
            Diagnostics.step("Audiobookshelf: access renewed", since: nil, area: "Source")
            return access
        } catch SourceError.signedOut(let source) {
            rejected = old
            refreshToken = nil
            Diagnostics.network.error("Audiobookshelf: refresh token rejected — sign in again")
            // Stored as well, so the next launch does not send the dead token again.
            await changed(token, "")
            throw SourceError.signedOut(source)
        }
    }

    /// `exp` from the middle part of a JWT — `nil` for the old permanent token (no `exp`)
    /// or anything that is not a JWT.
    static func expiry(of token: String) -> Date? {
        let parts = token.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var base = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base += String(repeating: "=", count: (4 - base.count % 4) % 4)
        guard let data = Data(base64Encoded: base),
            let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let exp = payload["exp"] as? Double
        else { return nil }
        return Date(timeIntervalSince1970: exp)
    }
}

extension SourceError {
    fileprivate var isSignedOut: Bool {
        if case .signedOut = self { return true }
        return false
    }
}

/// Puts the current token into every request that carries one and, after a 401, renews it
/// once and sends again. Requests without an `Authorization` line (sign-in, refresh) pass
/// through untouched — so the ~20 fetches of the source stay as they are.
struct AudiobookshelfAuthorizing: Transport {
    let base: any Transport
    let guardian: AudiobookshelfTokenGuard

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard request.value(forHTTPHeaderField: "Authorization") != nil else {
            return try await base.send(request)
        }
        var request = request
        let token = try await guardian.current()
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (data, response) = try await base.send(request)
        guard response.statusCode == 401, let new = try await guardian.afterRejection(of: token) else {
            return (data, response)
        }
        request.setValue("Bearer " + new, forHTTPHeaderField: "Authorization")
        return try await base.send(request)
    }
}
