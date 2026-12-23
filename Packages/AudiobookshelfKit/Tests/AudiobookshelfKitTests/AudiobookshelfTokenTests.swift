import Foundation
import SourcesKit
import SourcesKitMocks
import Synchronization
import Testing

@testable import AudiobookshelfKit

/// Audiobookshelf 3: access token for an hour, refresh token for 30 days. Shapes as in
/// `server/Auth.js` of 3.0.1 (`POST /login` and `POST /auth/refresh` with `x-return-tokens`).
/// What the source handed over for the keychain.
final class Stored: Sendable {
    let accounts = Mutex<[AudiobookshelfAccount]>([])
}

@Suite("Audiobookshelf-Tokens")
struct AudiobookshelfTokenTests {
    let server = URL(string: "https://hoerbuch.example")!

    private static func user(access: String? = nil, refresh: String? = nil, token: String? = nil) -> String {
        var fields = [
            #""id":"u1""#, #""username":"leser""#, #""mediaProgress":[]"#,
            #""permissions":{"download":true}"#,
        ]
        if let access { fields.append(#""accessToken":"\#(access)""#) }
        if let refresh { fields.append(#""refreshToken":"\#(refresh)""#) }
        if let token { fields.append(#""token":"\#(token)""#) }
        return "{" + fields.joined(separator: ",") + "}"
    }

    /// A JWT whose `exp` lies `seconds` from now — the signature is not checked by the app.
    private static func jwt(expiringIn seconds: TimeInterval) -> String {
        func part(_ text: String) -> String {
            Data(text.utf8).base64EncodedString()
                .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
        }
        let exp = Int(Date().timeIntervalSince1970 + seconds)
        return part(#"{"alg":"HS256"}"#) + "." + part(#"{"type":"access","exp":\#(exp)}"#) + ".sig"
    }

    private func source(
        _ t: MockTransport, token: String = "alt", refresh: String? = "r1",
        stored: Stored? = nil
    ) -> AudiobookshelfSource {
        AudiobookshelfSource(
            account: AudiobookshelfAccount(
                server: server, userId: "u1", username: "leser", token: token, refreshToken: refresh,
                mayFetch: true),
            transport: t
        ) { new in stored?.accounts.withLock { $0.append(new) } }
    }

    @Test("Signing in at 3.x asks for the pair and keeps both tokens")
    func signInPair() async throws {
        let t = MockTransport()
        t.answer("POST", "/login", with: .json(#"{"user":\#(Self.user(access: "a1", refresh: "r1"))}"#))
        let account = try await AudiobookshelfSource.signIn(
            server: server, username: "leser", password: "pw", transport: t)
        #expect(account.token == "a1")
        #expect(account.refreshToken == "r1")
        #expect(t.requests.first?.value(forHTTPHeaderField: "x-return-tokens") == "true")
    }

    @Test("Signing in at 2.x keeps the permanent token, without a refresh token")
    func signInLegacy() async throws {
        let t = MockTransport()
        t.answer("POST", "/login", with: .json(#"{"user":\#(Self.user(token: "dauer"))}"#))
        let account = try await AudiobookshelfSource.signIn(
            server: server, username: "leser", password: "pw", transport: t)
        #expect(account.token == "dauer")
        #expect(account.refreshToken == nil)
    }

    @Test("A 401 renews once, stores the pair first and repeats the fetch with the new token")
    func renewsAfter401() async throws {
        let t = MockTransport()
        t.answer("GET", "/api/me", with: .json(#"{"error":"Unauthorized"}"#, status: 401))
        t.answer("GET", "/api/me", with: .json(Self.user()))
        t.answer("POST", "/auth/refresh", with: .json(#"{"user":\#(Self.user(access: "neu", refresh: "r2"))}"#))
        let stored = Stored()
        let q = source(t, stored: stored)
        try await q.verify()
        #expect(t.paths == ["GET /api/me", "POST /auth/refresh", "GET /api/me"])
        #expect(t.requests[1].value(forHTTPHeaderField: "x-refresh-token") == "r1")
        #expect(t.requests[1].value(forHTTPHeaderField: "Authorization") == nil)
        #expect(t.requests[2].value(forHTTPHeaderField: "Authorization") == "Bearer neu")
        #expect(stored.accounts.withLock { $0.map(\.token) } == ["neu"])
        #expect(stored.accounts.withLock { $0.map(\.refreshToken) } == ["r2"])
        #expect(q.headerLines()["Authorization"] == "Bearer neu")
    }

    @Test("A refused refresh token is not sent again — the account stays signed out")
    func refusedRefreshNotRepeated() async throws {
        let t = MockTransport()
        t.answer("GET", "/api/me", with: .json(#"{"error":"Unauthorized"}"#, status: 401))
        t.answer("POST", "/auth/refresh", with: .json(#"{"error":"Invalid refresh token"}"#, status: 401))
        let q = source(t)
        await #expect(throws: SourceError.signedOut(q.identifier)) { try await q.verify() }
        await #expect(throws: SourceError.signedOut(q.identifier)) { try await q.verify() }
        #expect(t.paths.filter { $0 == "POST /auth/refresh" }.count == 1)
    }

    @Test("The old permanent token on a 3.x server: 401 stands, no refresh attempt")
    func legacyTokenSignedOut() async throws {
        let t = MockTransport()
        t.answer("GET", "/api/me", with: .json(#"{"error":"Unauthorized"}"#, status: 401))
        let q = source(t, token: "dauer", refresh: nil)
        await #expect(throws: SourceError.signedOut(q.identifier)) { try await q.verify() }
        #expect(t.paths == ["GET /api/me"])
    }

    @Test("A token that runs out within ten minutes is renewed before the fetch")
    func renewsEarly() async throws {
        let t = MockTransport()
        t.answer("GET", "/api/me", with: .json(Self.user()))
        t.answer("POST", "/auth/refresh", with: .json(#"{"user":\#(Self.user(access: "neu", refresh: "r2"))}"#))
        let q = source(t, token: Self.jwt(expiringIn: 120))
        try await q.verify()
        #expect(t.paths == ["POST /auth/refresh", "GET /api/me"])
        #expect(t.requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer neu")
    }

    @Test("A token with an hour left is used as it is")
    func freshTokenKept() async throws {
        let t = MockTransport()
        t.answer("GET", "/api/me", with: .json(Self.user()))
        let token = Self.jwt(expiringIn: 3600)
        try await source(t, token: token).verify()
        #expect(t.paths == ["GET /api/me"])
        #expect(t.requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer " + token)
    }
}
