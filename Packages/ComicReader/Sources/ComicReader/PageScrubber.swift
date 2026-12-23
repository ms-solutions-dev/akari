import DesignSystem
import SwiftUI

/// A place in the volume worth finding again: where the reader opened, a bookmark, a chapter.
public struct PageMark: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// Where this reading began - the page the reader opened on.
        case start
        /// Read further on another device.
        case elsewhere
        case bookmark
        case chapter
    }
    public let page: Int
    public let kind: Kind

    public init(page: Int, kind: Kind) {
        self.page = page
        self.kind = kind
    }
}

/// The arithmetic of the scrubber, apart from the view so it can be tested.
enum ScrubMath {
    /// Below this many points per page the coarse scrubber skips pages - from there the
    /// fine mode is offered.
    static let fineStep: CGFloat = 12
    /// How close (points) the finger must come to a mark for it to pull.
    static let snapRadius: CGFloat = 10

    /// The page under a fraction of the track (0 = first page, 1 = last).
    static func page(at fraction: Double, count: Int) -> Int {
        guard count > 1 else { return 1 }
        let f = min(max(fraction, 0), 1)
        return Int((f * Double(count - 1)).rounded()) + 1
    }

    static func fraction(of page: Int, count: Int) -> Double {
        guard count > 1 else { return 0 }
        return Double(min(max(page, 1), count) - 1) / Double(count - 1)
    }

    /// A mark within ``snapRadius`` points of the finger wins over the page under it.
    static func snapped(page: Int, marks: [Int], count: Int, length: CGFloat) -> Int {
        guard count > 1, length > 0 else { return page }
        let perPage = length / CGFloat(count - 1)
        let near = marks.min { abs($0 - page) < abs($1 - page) }
        guard let near, CGFloat(abs(near - page)) * perPage <= snapRadius else { return page }
        return near
    }

    /// Fine mode: from the page where the finger rested, one page per ``fineStep`` points.
    static func fine(anchor: Int, delta: CGFloat, count: Int) -> Int {
        min(max(anchor + Int((delta / fineStep).rounded(.towardZero)), 1), count)
    }

    /// Whether the track is too short for single pages - only then fine mode makes sense.
    static func coarse(count: Int, length: CGFloat) -> Bool {
        count > 1 && length / CGFloat(count - 1) < fineStep
    }
}

/// The page scrubber of the comic reader: horizontal under the pages, vertical at the edge
/// of the webtoon strip.
///
/// **Why its own control (variants 1A + 1C, chosen 23.12.):** 1,440 pages on a system slider are
/// four pages per point - no single page could be hit, and a slip threw the reader hundreds
/// of pages away. Here a resting finger switches to fine mode (one page per 12 pt), a magnifier
/// shows the target page before letting go, and marks (start, bookmarks) pull the finger in.
struct PageScrubber: View {
    let page: Int
    let count: Int
    var marks: [PageMark] = []
    var axis: Axis = .horizontal
    /// Right-to-left: the first page at the right end, as the pages themselves.
    var reversed = false
    /// The page under the finger while dragging, `nil` after letting go.
    let scrub: (Int?) -> Void
    let commit: (Int) -> Void
    let thumbnail: (Int) async -> CGImage?

    @State private var target: Int?
    @State private var fineAnchor: (page: Int, at: CGFloat)?
    @State private var lastAt: CGFloat = 0
    @State private var restClock = 0
    @State private var image: CGImage?
    @Environment(\.accessibilityReduceMotion) private var calm

    /// How long the finger must rest before fine mode starts.
    static let rest: Duration = .milliseconds(450)

    var body: some View {
        GeometryReader { geometry in
            let length = axis == .horizontal ? geometry.size.width : geometry.size.height
            let shown = target ?? page
            let f = ScrubMath.fraction(of: shown, count: count)
            ZStack(alignment: axis == .horizontal ? .leading : .top) {
                track(length: length, fraction: f)
                ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                    tick(mark)
                        .offset(offset(ScrubMath.fraction(of: mark.page, count: count), length: length, size: 3))
                }
                Circle()
                    .fill(.white)
                    .frame(width: target == nil ? 22 : 28, height: target == nil ? 22 : 28)
                    .shadow(radius: 2)
                    .offset(offset(f, length: length, size: target == nil ? 22 : 28))
                if let target {
                    magnifier(target)
                        .offset(magnifierOffset(f, length: length))
                        .allowsHitTesting(false)
                }
            }
            .frame(
                width: axis == .horizontal ? length : nil, height: axis == .vertical ? length : nil,
                alignment: axis == .horizontal ? .leading : .top
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(drag(length: length))
        }
        .frame(
            width: axis == .vertical ? TapTarget.atLeast : nil,
            height: axis == .horizontal ? TapTarget.atLeast : nil
        )
        .task(id: target) {
            guard let target else {
                image = nil
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            image = await thumbnail(target)
        }
        .task(id: restClock) {
            guard restClock > 0, target != nil, fineAnchor == nil else { return }
            try? await Task.sleep(for: Self.rest)
            guard !Task.isCancelled, let target, fineAnchor == nil else { return }
            fineAnchor = (target, lastAt)
            Haptics.selection()
        }
        .accessibilityElement()
        .accessibilityLabel(Text(app: "reader.page"))
        .accessibilityValue(Text(verbatim: Wording.phrase("reader.pageOf", page, count)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: commit(min(page + 1, count))
            case .decrement: commit(max(page - 1, 1))
            @unknown default: break
            }
        }
    }

    private func track(length: CGFloat, fraction: Double) -> some View {
        let filled = CGFloat(fraction) * length
        return ZStack(alignment: axis == .horizontal ? (reversed ? .trailing : .leading) : .top) {
            Capsule().fill(.white.opacity(0.25))
            Capsule().fill(.white)
                .frame(
                    width: axis == .horizontal ? filled : 4, height: axis == .vertical ? filled : 4)
        }
        .frame(width: axis == .horizontal ? length : 4, height: axis == .vertical ? length : 4)
    }

    private func tick(_ mark: PageMark) -> some View {
        let color: Color =
            switch mark.kind {
            case .start: .white
            case .elsewhere: .orange
            case .bookmark: .accentColor
            case .chapter: .white.opacity(0.6)
            }
        return Capsule()
            .fill(color)
            .frame(width: axis == .horizontal ? 3 : 14, height: axis == .horizontal ? 14 : 3)
    }

    private func magnifier(_ target: Int) -> some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.2))
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
            .frame(width: 84, height: 120)
            HStack(spacing: 4) {
                Text(verbatim: Wording.phrase("reader.pageOf", target, count))
                    .font(.caption.monospacedDigit().weight(.semibold))
                if fineAnchor != nil {
                    Text(app: "reader.fine")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 5)
                        .background(Color.accentColor, in: Capsule())
                }
            }
            .foregroundStyle(.white)
        }
        .padding(8)
        .background(Color.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 12))
    }

    /// Where along the track something of `size` sits for a fraction.
    private func offset(_ fraction: Double, length: CGFloat, size: CGFloat) -> CGSize {
        let f = axis == .horizontal && reversed ? 1 - fraction : fraction
        let along = CGFloat(f) * length - size / 2
        return axis == .horizontal
            ? CGSize(width: along, height: 0) : CGSize(width: (TapTarget.atLeast - size) / 2 - 2, height: along)
    }

    /// Above the thumb (horizontal), to its left (vertical), kept on screen.
    private func magnifierOffset(_ fraction: Double, length: CGFloat) -> CGSize {
        let f = axis == .horizontal && reversed ? 1 - fraction : fraction
        let along = CGFloat(f) * length
        if axis == .horizontal {
            return CGSize(width: min(max(along - 50, 0), max(length - 100, 0)), height: -170)
        }
        return CGSize(width: -120, height: min(max(along - 80, 0), max(length - 170, 0)))
    }

    private func drag(length: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let raw = axis == .horizontal ? value.location.x : value.location.y
                let at = axis == .horizontal && reversed ? length - raw : raw
                let new: Int
                if let anchor = fineAnchor {
                    new = ScrubMath.fine(anchor: anchor.page, delta: at - anchor.at, count: count)
                } else {
                    let plain = ScrubMath.page(at: Double(at / max(length, 1)), count: count)
                    new = ScrubMath.snapped(
                        page: plain, marks: marks.map(\.page), count: count, length: length)
                    if new != plain, new != target { Haptics.selection() }
                }
                if fineAnchor != nil, new != target { Haptics.selection() }
                // A resting finger (moved less than 3 pt) restarts the clock for fine mode -
                // only where the track is too short for single pages.
                if abs(at - lastAt) >= 3 || target == nil {
                    lastAt = at
                    if fineAnchor == nil, ScrubMath.coarse(count: count, length: length) { restClock += 1 }
                }
                if target == nil { withAnimation(Motion.fast(calm)) { target = new } } else { target = new }
                scrub(new)
            }
            .onEnded { _ in
                if let target { commit(target) }
                withAnimation(Motion.fast(calm)) { target = nil }
                fineAnchor = nil
                restClock = 0
                scrub(nil)
            }
    }
}
