import CoreGraphics
import Foundation

// What the widget gallery shows before there's anything real: the design's made-up songs, with plain
// coloured covers.
nonisolated enum Samples {
    static var nowPlaying: NowPlayingState {
        NowPlayingState(
            songId: "sample", title: "Crowded Days", artist: "Follow Theory", image: "", isPlaying: true, isMoving: false,
            elapsedSec: 64, durationSec: 151, savedAt: .now
        )
    }

    static let lyric = LyricLineState(
        songId: "sample", title: "Crowded Days", artist: "Follow Theory", image: "", line: "Left the city with the radio on low"
    )
    static let lyricMoment = LyricSchedule.Moment(
        now: .init(id: 0, line: lyric.line), next: .init(id: 1, line: "Every window open wide")
    )

    static let chart = TrendingChart(title: "Trending", albums: [
        ChartAlbum(id: "1", title: "Glass Hours", artist: "Nova Reyes", image: "", move: .up(5)),
        ChartAlbum(id: "2", title: "Static Bloom", artist: "Okomi", image: "", move: .up(3)),
        ChartAlbum(id: "3", title: "Spring in Tucson", artist: "Lee Fenwick", image: "", move: .down(1)),
        ChartAlbum(id: "4", title: "Big Weather", artist: "Della Mars", image: "", move: .new),
        ChartAlbum(id: "5", title: "Mirrorball", artist: "Quiethouse", image: "", move: .up(2)),
    ])

    static let release = NewRelease(
        id: "sample", title: "P.I.D.", artist: "Quiethouse", image: "", artistImage: "", when: "New today", isNew: true
    )

    static let recents: [RecentItem] = [
        ("Long way home", RecentItem.Kind.playlist), ("Film, Noise, Etc.", .album), ("Mirrorball", .album),
        ("Spring in Tucson", .song), ("Low Signal", .album),
    ].map { title, kind in
        RecentItem(kind: kind, itemId: title, title: title, image: "", playedAt: .now)
    }

    // A cover for a sample: two colours, picked by `seed`, running into each other.
    static func cover(_ seed: Int) -> CGImage? {
        let pairs: [[(CGFloat, CGFloat, CGFloat)]] = [
            [(0.98, 0.52, 0.28), (0.36, 0.10, 0.34)],
            [(0.20, 0.62, 0.66), (0.06, 0.14, 0.32)],
            [(0.93, 0.76, 0.42), (0.62, 0.22, 0.20)],
            [(0.56, 0.48, 0.92), (0.16, 0.08, 0.30)],
            [(0.52, 0.78, 0.46), (0.08, 0.26, 0.24)],
        ]
        let side = 240
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let pair = pairs[seed % pairs.count].map { CGColor(colorSpace: space, components: [$0.0, $0.1, $0.2, 1])! }
        guard let gradient = CGGradient(colorsSpace: space, colors: pair as CFArray, locations: [0, 1]),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { return nil }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: side), end: CGPoint(x: side, y: 0), options: [])
        context.setFillColor(pair[0].copy(alpha: 0.55)!)
        let ball = CGFloat(side) * 0.5
        context.fillEllipse(in: CGRect(x: CGFloat(side) * 0.42, y: CGFloat(side) * 0.12, width: ball, height: ball))
        return context.makeImage()
    }
}
