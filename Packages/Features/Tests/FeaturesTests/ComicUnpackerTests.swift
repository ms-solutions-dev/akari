import Device
import Foundation
import Testing

@testable import Features

/// Comics as one file: unpacked into pages in reading order; RAR is refused honestly.
@Suite("Comic files")
struct ComicUnpackerTests {
    private func temporary() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "comic-\(UUID().uuidString)")
    }

    @Test("A CBZ becomes its images in reading order, without the other files")
    func cbz() throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let archive = root.appending(path: "band.cbz")
        let data = Zip.archive([
            ("Band 1/002.png", Data([2])), ("Band 1/001.jpg", Data([1])), ("ComicInfo.xml", Data("<x/>".utf8)),
            ("Band 1/010.jpg", Data([10])),
        ])
        try data.write(to: archive)
        let target = root.appending(path: "entpackt")
        try ComicUnpacker.unpack(archive, to: target)
        let pages = ComicUnpacker.pages(in: target)
        #expect(pages.count == 3)
        #expect(try pages.map { try Data(contentsOf: $0).first } == [1, 2, 10])
        #expect(FileManager.default.fileExists(atPath: target.appending(path: "fertig").path))
    }

    @Test("A RAR archive is not unpacked but named")
    func rar() throws {
        let root = temporary()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let archive = root.appending(path: "band.cbr")
        try Data("Rar!\u{1A}\u{07}\u{00}".utf8).write(to: archive)
        #expect(throws: ComicUnpacker.Failure.unsupported) {
            try ComicUnpacker.unpack(archive, to: root.appending(path: "entpackt"))
        }
    }
}
