import AVFoundation
import MediaPlayer
import UIKit

// Albums' moving covers on the lock screen (iOS 26 and later). Apple makes two shapes: square, and
// tall (3:4) for the lock screen; each iPhone says which it shows (only tall on iOS 27). The lock
// screen only takes a video file saved on the phone, not a stream, so the first time it shows an
// album's moving cover, the cover's stream is saved as one file. (Apple's moving-cover streams play
// a single MP4 in pieces, so the pieces are downloaded and joined back up.) A still shows until the
// file is ready, and whenever the phone holds back motion: Low Power Mode, Reduce Motion, a hot
// phone. Files are kept for next time, the newest `keep` of them.
nonisolated enum LockScreenMotion {
    enum Shape: String, CaseIterable, Sendable {
        case square
        case tall

        // Its place in the lock screen's info.
        @available(iOS 26, *)
        var key: String {
            switch self {
            case .square: MPNowPlayingInfoProperty1x1AnimatedArtwork
            case .tall: MPNowPlayingInfoProperty3x4AnimatedArtwork
            }
        }
    }

    // The shapes this iPhone's lock screen shows.
    @available(iOS 26, *)
    static var shapes: [Shape] {
        let keys = MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys
        return Shape.allCases.filter { keys.contains($0.key) }
    }

    // The picture the lock screen shows before the video plays, and whenever it can't play it.
    struct Still: @unchecked Sendable {
        let image: UIImage
        // The video's first frame (else the album's cover).
        let fromVideo: Bool
    }

    // The album's moving cover in one shape. The songs of an album share it, so moving to the
    // next song doesn't start it over. `still` is made beforehand (`still(album:shape:cover:)`), so
    // it's handed over the moment the lock screen asks, as Apple asks; the video is saved when it's
    // first asked for.
    @available(iOS 26, *)
    static func artwork(album: String, shape: Shape, stream: URL, still: Still) -> MPMediaItemAnimatedArtwork {
        MPMediaItemAnimatedArtwork(
            // The still is part of what the lock screen remembers under this name, so a different
            // still gets a different name.
            artworkID: "album-\(album)-\(shape.rawValue)-\(still.fromVideo ? "frame" : "cover")",
            // Asked for as the phone locks, while the app is leaving the screen, and kept for the
            // Always On screen (which shows it instead of the video). Too slow or failed here means
            // a black Always On screen.
            previewImageRequestHandler: { _ in still.image },
            videoAssetFileURLRequestHandler: { size in
                await MotionFiles.shared.file(album: album, shape: shape, stream: stream, pixels: Int(size.width))
            }
        )
    }

    // Makes the still. It has to be the video's shape, or the lock screen drops the moving cover:
    // the video's first frame if it's saved already; else the album's cover (its middle, 3 wide by
    // 4 tall, for the tall one). Drawn ahead of time, so handing it over takes no work.
    static func still(album: String, shape: Shape, cover: UIImage) async -> Still? {
        if let saved = MotionFiles.saved(album: album, shape: shape) {
            let frames = AVAssetImageGenerator(asset: AVURLAsset(url: saved))
            frames.appliesPreferredTrackTransform = true
            if let first = try? await frames.image(at: .zero) {
                let image = UIImage(cgImage: first.image)
                return Still(image: await image.byPreparingForDisplay() ?? image, fromVideo: true)
            }
        }
        guard let image = shape == .tall ? tallMiddle(of: cover) : cover else { return nil }
        return Still(image: await image.byPreparingForDisplay() ?? image, fromVideo: false)
    }

    private static func tallMiddle(of image: UIImage) -> UIImage? {
        guard let picture = image.cgImage else { return nil }
        let width = min(picture.width, picture.height * 3 / 4)
        let height = width * 4 / 3
        let middle = CGRect(x: (picture.width - width) / 2, y: (picture.height - height) / 2, width: width, height: height)
        guard let cut = picture.cropping(to: middle) else { return nil }
        return UIImage(cgImage: cut, scale: image.scale, orientation: image.imageOrientation)
    }
}

// Moving covers saved as video files, one per album and shape, in the app's caches.
actor MotionFiles {
    nonisolated static let shared = MotionFiles()

    // Files kept; older ones are deleted as new ones arrive.
    private static let keep = 24
    // Loads in progress, so asking twice downloads once.
    private var loads: [String: Task<URL?, Never>] = [:]

    // The album's moving cover in `shape` as a file on the phone, downloading it first if needed
    // (`pixels` wide where the stream has that). nil if it can't be saved.
    func file(album: String, shape: LockScreenMotion.Shape, stream: URL, pixels: Int) async -> URL? {
        guard let saved = Self.place(album: album, shape: shape) else { return nil }
        if FileManager.default.fileExists(atPath: saved.path) {
            Self.markUsed(saved)
            return saved
        }
        let name = saved.lastPathComponent
        if let load = loads[name] { return await load.value }
        let load = Task { await Self.save(stream, pixels: pixels, to: saved) }
        loads[name] = load
        let result = await load.value
        loads[name] = nil
        return result
    }

    // The file, if it's been saved.
    nonisolated static func saved(album: String, shape: LockScreenMotion.Shape) -> URL? {
        guard let file = place(album: album, shape: shape), FileManager.default.fileExists(atPath: file.path) else { return nil }
        return file
    }

    nonisolated private static func place(album: String, shape: LockScreenMotion.Shape) -> URL? {
        let name = album.filter { $0.isLetter || $0.isNumber }
        guard !name.isEmpty else { return nil }
        return folder.appending(path: "\(name)-\(shape.rawValue).mp4")
    }

    nonisolated private static var folder: URL {
        URL.cachesDirectory.appending(path: "LockScreenMotion", directoryHint: .isDirectory)
    }

    nonisolated private static func save(_ stream: URL, pixels: Int, to saved: URL) async -> URL? {
        do {
            let pieces = try await HLSPlaylist.pieces(of: stream, pixels: pixels)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Downloaded elsewhere first, so a half-saved file is never handed out. It's named
            // .mp4 from the start: iOS goes by the name to tell a video file is one.
            let partial = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
            FileManager.default.createFile(atPath: partial.path, contents: nil)
            defer { try? FileManager.default.removeItem(at: partial) }
            let file = try FileHandle(forWritingTo: partial)
            for piece in pieces {
                try file.write(contentsOf: try await piece.download())
            }
            try file.close()
            // Only a file that plays is kept.
            guard try await AVURLAsset(url: partial).load(.isPlayable) else { return nil }
            try? FileManager.default.removeItem(at: saved)
            try FileManager.default.moveItem(at: partial, to: saved)
            tidy()
            return saved
        } catch {
            return nil
        }
    }

    nonisolated private static func markUsed(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
    }

    // Deletes all but the `keep` most recently used files.
    nonisolated private static func tidy() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let videos = files
            .filter { $0.pathExtension == "mp4" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        for (file, _) in videos.dropFirst(keep) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

// Reads a moving cover's HLS stream: picks one size from its list, then lists the parts of that
// size's video file in order (the header, then each piece), joining pieces that sit next to each
// other in the same file so each file downloads in as few requests as possible.
nonisolated private enum HLSPlaylist {
    struct Piece {
        let url: URL
        // Bytes from `start`, `count` long; the whole file when nil.
        var range: (start: Int, count: Int)?

        func download() async throws -> Data {
            var request = URLRequest(url: url)
            if let range {
                request.setValue("bytes=\(range.start)-\(range.start + range.count - 1)", forHTTPHeaderField: "Range")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let range else {
                guard status == 200 else { throw URLError(.badServerResponse) }
                return data
            }
            switch status {
            case 206 where data.count == range.count:
                return data
            // A server that ignores the range sends the whole file.
            case 200 where data.count >= range.start + range.count:
                return data.subdata(in: range.start..<(range.start + range.count))
            default:
                throw URLError(.badServerResponse)
            }
        }
    }

    // Widths above this aren't worth the download: Apple's 1920px-wide square covers are around
    // 17 MB and its 1662px-wide tall ones around 20 MB; their 1080px ones are around 4 MB.
    static let largest = 1080

    // The parts to download for the size closest to `pixels` wide (the narrowest at least that
    // wide, up to `largest`), in order.
    static func pieces(of stream: URL, pixels: Int) async throws -> [Piece] {
        let main = try await text(of: stream)
        let media: (url: URL, text: String)
        if main.contains("#EXT-X-STREAM-INF") {
            let width = pixels > 0 ? min(pixels, largest) : largest
            guard let size = pick(from: main, base: stream, pixels: width) else {
                throw URLError(.cannotParseResponse)
            }
            media = (size, try await text(of: size))
        } else {
            media = (stream, main)
        }
        return try parts(of: media.text, base: media.url)
    }

    private static func text(of url: URL) async throws -> String {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let text = String(data: data, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        return text
    }

    // From the list of sizes: SDR only; the narrowest at least about `pixels` wide (Apple's sizes
    // are a few pixels off, such as 1078 for 1080), else the widest no wider than `largest`, else
    // the narrowest; and of those, the one with the smallest download.
    private static func pick(from list: String, base: URL, pixels: Int) -> URL? {
        struct Size { let url: URL; let width: Int; let bandwidth: Int }
        var sizes: [Size] = []
        let lines = list.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        for (index, line) in lines.enumerated() where line.hasPrefix("#EXT-X-STREAM-INF:") {
            let info = attributes(String(line.dropFirst("#EXT-X-STREAM-INF:".count)))
            if let range = info["VIDEO-RANGE"], range != "SDR" { continue }
            guard let next = lines[(index + 1)...].first(where: { !$0.isEmpty && !$0.hasPrefix("#") }),
                  let url = URL(string: next, relativeTo: base)?.absoluteURL,
                  let width = info["RESOLUTION"]?.split(separator: "x").first.flatMap({ Int($0) })
            else { continue }
            sizes.append(Size(url: url, width: width, bandwidth: Int(info["BANDWIDTH"] ?? "") ?? .max))
        }
        let wide = sizes.filter { Double($0.width) >= Double(pixels) * 0.95 }
        let candidates: [Size]
        if let narrowest = wide.map(\.width).min() {
            candidates = wide.filter { $0.width == narrowest }
        } else {
            let width = sizes.map(\.width).filter { $0 <= largest }.max() ?? sizes.map(\.width).min()
            candidates = sizes.filter { $0.width == width }
        }
        return candidates.min { $0.bandwidth < $1.bandwidth }?.url
    }

    // A size's playlist → its file's parts in order. Throws for anything this can't join into one
    // playable file (encrypted streams, no pieces).
    private static func parts(of playlist: String, base: URL) throws -> [Piece] {
        var pieces: [Piece] = []
        // Where the last piece of each file ended, for a byte range that leaves out its start.
        var ends: [URL: Int] = [:]
        var pendingRange: (count: Int, start: Int?)?

        func add(_ url: URL, _ range: (count: Int, start: Int?)?) {
            guard let range else {
                pieces.append(Piece(url: url, range: nil))
                return
            }
            let start = range.start ?? ends[url] ?? 0
            ends[url] = start + range.count
            // Right after the last piece of the same file: make that piece longer instead.
            if let last = pieces.last, last.url == url, let lastRange = last.range,
               lastRange.start + lastRange.count == start {
                pieces[pieces.count - 1].range = (lastRange.start, lastRange.count + range.count)
            } else {
                pieces.append(Piece(url: url, range: (start, range.count)))
            }
        }

        for raw in playlist.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-KEY:") {
                if attributes(String(line.dropFirst("#EXT-X-KEY:".count)))["METHOD"] != "NONE" {
                    throw URLError(.cannotDecodeContentData)
                }
            } else if line.hasPrefix("#EXT-X-MAP:") {
                let info = attributes(String(line.dropFirst("#EXT-X-MAP:".count)))
                guard let uri = info["URI"], let url = URL(string: uri, relativeTo: base)?.absoluteURL else {
                    throw URLError(.cannotParseResponse)
                }
                add(url, info["BYTERANGE"].flatMap(byteRange))
            } else if line.hasPrefix("#EXT-X-BYTERANGE:") {
                pendingRange = byteRange(String(line.dropFirst("#EXT-X-BYTERANGE:".count)))
            } else if !line.hasPrefix("#") {
                guard let url = URL(string: line, relativeTo: base)?.absoluteURL else { throw URLError(.cannotParseResponse) }
                add(url, pendingRange)
                pendingRange = nil
            }
        }
        guard !pieces.isEmpty else { throw URLError(.cannotParseResponse) }
        return pieces
    }

    // "1588204@816" → 1588204 bytes from byte 816; "1588204" → from where the last one ended.
    private static func byteRange(_ text: String) -> (count: Int, start: Int?)? {
        let parts = text.split(separator: "@")
        guard let count = parts.first.flatMap({ Int($0) }) else { return nil }
        return (count, parts.count > 1 ? Int(parts[1]) : nil)
    }

    // `A=1,B="x,y",C=z` → ["A": "1", "B": "x,y", "C": "z"].
    private static func attributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var key = ""
        var value = ""
        var readingValue = false
        var quoted = false
        func finish() {
            if !key.isEmpty { result[key] = value }
            key = ""
            value = ""
            readingValue = false
        }
        for character in text {
            if readingValue {
                if character == "\"" {
                    quoted.toggle()
                } else if character == "," && !quoted {
                    finish()
                } else {
                    value.append(character)
                }
            } else if character == "=" {
                readingValue = true
            } else {
                key.append(character)
            }
        }
        finish()
        return result
    }
}
