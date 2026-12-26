import CoreGraphics
import CryptoKit
import Foundation
import ImageIO

// Covers on disk in the shared folder, so a widget draws at once from the file the app (or an earlier
// refresh) left there. The oldest go when there are too many.
nonisolated enum CoverStore {
    private static let limit = 80

    // Big enough for the largest place a widget shows one (about 1090 pixels wide, cropped).
    static let largePixels = 800
    static let smallPixels = 240

    private static let folder: URL = {
        let folder = SharedStore.folder.appending(path: "Covers", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    // The picture at `url`, from disk or downloaded, at most `pixels` on its longer side. Decoding it
    // at that size matters: a widget may only use 30 MB of memory.
    static func picture(at url: URL?, pixels: Int) async -> CGImage? {
        guard let url, let file = await file(for: url) else { return nil }
        return decode(file, pixels: pixels)
    }

    // Makes sure the picture at `url` is on disk, and says where. Nil if it couldn't be downloaded.
    @discardableResult
    static func file(for url: URL) async -> URL? {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let file = folder.appending(path: name)
        let files = FileManager.default
        if files.fileExists(atPath: file.path) {
            // Used again, so it's the last to go.
            try? files.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
            return file
        }
        let request = URLRequest(url: url, timeoutInterval: 15)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              (try? data.write(to: file, options: .atomic)) != nil
        else { return nil }
        prune()
        return file
    }

    private static func decode(_ file: URL, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func prune() {
        let files = FileManager.default
        guard let all = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]),
              all.count > limit
        else { return }
        let dated = all.map { file in
            (file, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(all.count - limit) {
            try? files.removeItem(at: file)
        }
    }
}
