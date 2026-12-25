import SourcesKit
import Testing

@testable import ComicReader

@Suite("Webtoon by page shape")
struct WebtoonGuessTests {
    @Test("Tall slices are a webtoon; manga pages, spreads and too few pages are not")
    func guess() {
        let slice = PageSize(width: 800, height: 2400)
        let page = PageSize(width: 1100, height: 1600)
        #expect(ReadingDefaults.looksLikeWebtoon(Array(repeating: slice, count: 10)))
        #expect(ReadingDefaults.looksLikeWebtoon([page] + Array(repeating: slice, count: 4)))
        #expect(!ReadingDefaults.looksLikeWebtoon(Array(repeating: page, count: 40)))
        #expect(!ReadingDefaults.looksLikeWebtoon([slice, slice]))
        #expect(!ReadingDefaults.looksLikeWebtoon([PageSize(width: 0, height: 0), slice, slice]))
    }
}
