import Testing

@testable import ComicReader

@Suite("Seitenregler")
struct PageScrubberTests {

    @Test("Ends and middle: fraction to page and back")
    func ends() {
        #expect(ScrubMath.page(at: 0, count: 1440) == 1)
        #expect(ScrubMath.page(at: 1, count: 1440) == 1440)
        #expect(ScrubMath.page(at: -0.2, count: 1440) == 1)
        #expect(ScrubMath.page(at: 1.3, count: 1440) == 1440)
        #expect(ScrubMath.page(at: ScrubMath.fraction(of: 812, count: 1440), count: 1440) == 812)
        #expect(ScrubMath.page(at: 0.5, count: 1) == 1)
    }

    @Test("A mark within ten points pulls the finger, farther away it does not")
    func snap() {
        // 1,441 pages on 360 pt: four pages per point.
        #expect(ScrubMath.snapped(page: 830, marks: [812], count: 1441, length: 360) == 812)
        #expect(ScrubMath.snapped(page: 900, marks: [812], count: 1441, length: 360) == 900)
        #expect(ScrubMath.snapped(page: 830, marks: [], count: 1441, length: 360) == 830)
        #expect(ScrubMath.snapped(page: 830, marks: [700, 820], count: 1441, length: 360) == 820)
    }

    @Test("Fine mode: one page per twelve points from the resting page, within the volume")
    func fine() {
        #expect(ScrubMath.fine(anchor: 812, delta: 0, count: 1440) == 812)
        #expect(ScrubMath.fine(anchor: 812, delta: 11, count: 1440) == 812)
        #expect(ScrubMath.fine(anchor: 812, delta: 12, count: 1440) == 813)
        #expect(ScrubMath.fine(anchor: 812, delta: -36, count: 1440) == 809)
        #expect(ScrubMath.fine(anchor: 2, delta: -120, count: 1440) == 1)
        #expect(ScrubMath.fine(anchor: 1439, delta: 120, count: 1440) == 1440)
    }

    @Test("Fine mode only where the track is too short for single pages")
    func coarse() {
        #expect(ScrubMath.coarse(count: 1440, length: 360))
        #expect(!ScrubMath.coarse(count: 20, length: 360))
        #expect(!ScrubMath.coarse(count: 1, length: 360))
    }
}
