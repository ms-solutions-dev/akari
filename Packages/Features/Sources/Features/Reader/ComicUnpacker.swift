import Bedrock
import CryptoKit
import Device
import DesignSystem
import Foundation
import OfflineStore
import SourcesKit
import SwiftUI

/// Comics a server hands over as one file (Grimmory, WebDAV without a finished directory,
/// OPDS without a page stream) as pages on the device: fetch the file (or take the kept one),
/// unpack it into `Zwischenspeicher/comics/<digest>/`, and give the comic reader the page
/// files. Before, these volumes showed "The reader comes with one of the next versions".
///
/// CBZ is a ZIP and unpacks with ``Zip``; CBR is a RAR archive, for which the app has no
/// decoder - that one gets an honest message instead of a dead promise.
enum ComicUnpacker {

    enum Failure: Error, Equatable {
        /// Not a ZIP: RAR, 7z, or something else.
        case unsupported
        /// A ZIP without a single image.
        case noPages
    }

    static var folder: URL { Cache.folder.appending(path: "comics") }

    /// The folder for one volume.
    static func folder(for identifier: TitleID) -> URL {
        let digest = SHA256.hash(data: Data(identifier.description.utf8))
        return folder.appending(path: digest.prefix(12).map { String(format: "%02x", $0) }.joined())
    }

    /// The pages if this volume is already unpacked.
    static func unpacked(_ identifier: TitleID) -> [URL]? {
        let target = folder(for: identifier)
        guard FileManager.default.fileExists(atPath: target.appending(path: "fertig").path) else { return nil }
        let pages = pages(in: target)
        return pages.isEmpty ? nil : pages
    }

    /// Fetches and unpacks; the file itself goes away afterwards (the pages are what is read).
    static func pages(
        for identifier: TitleID, content: ContentSource, kept: [URL]?, headerLines: [String: String],
        transport: any Transport, progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> [URL] {
        if let present = unpacked(identifier) { return present }
        guard case .file(let address, let size, let rangeCapable) = content else { throw Failure.unsupported }
        let archive: URL
        var fetched = false
        if let local = kept?.first, FileManager.default.fileExists(atPath: local.path) {
            archive = local
        } else {
            archive = try await TempFile.fetch(
                address, size: size, rangeCapable: rangeCapable, headerLines: headerLines, transport: transport
            ) { _, fraction in progress(fraction * 0.9) }
            fetched = true
        }
        let target = folder(for: identifier)
        let start = Date()
        try await Task.detached(priority: .userInitiated) {
            try unpack(archive, to: target)
        }.value
        if fetched { try? FileManager.default.removeItem(at: archive) }
        progress(1)
        let pages = pages(in: target)
        Diagnostics.step("Comic unpacked: \(pages.count) pages", since: start, area: "Reader")
        return pages
    }

    /// The archive's images in reading order as `00000.jpg …`, then the marker.
    nonisolated static func unpack(_ archive: URL, to target: URL) throws {
        let handle = try FileHandle(forReadingFrom: archive)
        let magic = try handle.read(upToCount: 4) ?? Data()
        try handle.close()
        guard magic.starts(with: [0x50, 0x4B]) else { throw Failure.unsupported }
        let zip = try Zip(url: archive)
        let entries = FileMetadata.pages(zip)
        guard !entries.isEmpty else { throw Failure.noPages }
        try? FileManager.default.removeItem(at: target)
        let pages = target.appending(path: "seiten", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pages, withIntermediateDirectories: true)
        for (i, e) in entries.enumerated() {
            let fileExtension = (e.name as NSString).pathExtension.lowercased()
            try zip.content(e).write(to: pages.appending(path: String(format: "%05d.", i) + fileExtension))
        }
        try Data().write(to: target.appending(path: "fertig"))
    }

    nonisolated static func pages(in target: URL) -> [URL] {
        let pages = target.appending(path: "seiten", directoryHint: .isDirectory)
        let names =
            (try? FileManager.default.contentsOfDirectory(
                at: pages, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return names.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// While a comic file is fetched and unpacked: cover, name, progress - or why it cannot open.
struct UnpackingView: View {
    let title: Title
    let fraction: Double?
    let unsupported: Bool
    let failed: Bool
    let retry: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Cover(title, width: 140)
            Text(verbatim: title.name)
                .font(Typography.title(.title3))
                .multilineTextAlignment(.center)
            if unsupported {
                Text(app: "comic.unpack.unsupported")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.75))
            } else if failed {
                Text(app: "comic.unpack.failed")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.75))
                Button(action: retry) { Text(app: "disruption.again") }
                    .buttonStyle(.borderedProminent)
            } else {
                ProgressView(value: fraction ?? 0)
                    .tint(.white)
                    .frame(maxWidth: 220)
                Text(app: "comic.unpack.loading")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Button(action: close) { Text(app: "action.close") }
                .padding(.top, 8)
        }
        .foregroundStyle(.white)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
