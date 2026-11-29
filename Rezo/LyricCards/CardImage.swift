import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// The cover's colour and the saved image.
enum CardImage {
    // MARK: - The cover's hue

    // The cover's dominant hue, from a 24 × 24 sample: the average of its colourful pixels (near-greys
    // are skipped), as rezo-web's useCoverTone works it out. The fallback for a cover with no
    // colour to speak of. (The handoff wants this precomputed per release on the server; until
    // rezo-srv has it, it's worked out here, the same way as on the web.)
    static func tone(of image: CGImage?) -> Tone {
        guard let image, let hue = sampleHue(image) else { return .fallback }
        return Tone(h: hue, c: Tone.fallback.c)
    }

    private static func sampleHue(_ image: CGImage) -> Double? {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        for k in stride(from: 0, to: pixels.count, by: 4) {
            let (pr, pg, pb) = (Int(pixels[k]), Int(pixels[k + 1]), Int(pixels[k + 2]))
            if max(pr, pg, pb) - min(pr, pg, pb) < 30 { continue }
            r += Double(pr)
            g += Double(pg)
            b += Double(pb)
            n += 1
        }
        guard n > 0 else { return nil }
        (r, g, b) = (r / n, g / n, b / n)
        let top = max(r, g, b)
        let spread = top - min(r, g, b)
        guard spread > 0 else { return nil }
        var hue: Double
        if top == r {
            hue = ((g - b) / spread).truncatingRemainder(dividingBy: 6)
        } else if top == g {
            hue = (b - r) / spread + 2
        } else {
            hue = (r - g) / spread + 4
        }
        hue *= 60
        return (hue < 0 ? hue + 360 : hue).rounded()
    }

    // MARK: - The PNG

    // What's written into the image so a shared card leads back to the song.
    struct Meta {
        let songId: String
        let title: String
        let artist: String
        let url: URL
    }

    // The card as a 1080 × 1920 sRGB PNG, carrying the song's id and link as XMP.
    @MainActor
    static func png(style: CardStyle, song: CardSong, picked: [CardLine], tone: Tone, meta: Meta) -> Data? {
        let renderer = ImageRenderer(content: LyricCardView(style: style, song: song, picked: picked, tone: tone))
        renderer.scale = LyricCards.exportScale
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return withXMP(data as Data, xmp: xmpPacket(meta)) ?? data as Data
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    // The same packet rezo-web writes.
    private static func xmpPacket(_ meta: Meta) -> String {
        [
            "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?>",
            "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">",
            "<rdf:Description rdf:about=\"\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:rezo=\"https://rezonance.in/ns/card/1.0/\">",
            "<dc:title><rdf:Alt><rdf:li xml:lang=\"x-default\">\(escaped("\(meta.title) · \(meta.artist)"))</rdf:li></rdf:Alt></dc:title>",
            "<dc:source>\(escaped(meta.url.absoluteString))</dc:source>",
            "<rezo:songId>\(escaped(meta.songId))</rezo:songId>",
            "</rdf:Description></rdf:RDF></x:xmpmeta>",
            "<?xpacket end=\"r\"?>",
        ].joined()
    }

    // The PNG with an iTXt chunk holding `xmp` (keyword XML:com.adobe.xmp, uncompressed) right
    // after its header chunk. nil if it isn't a PNG as expected.
    private static func withXMP(_ png: Data, xmp: String) -> Data? {
        let bytes = [UInt8](png)
        // The signature (8), then IHDR: length (4), type (4), 13 bytes of data, CRC (4).
        let headerEnd = 8 + 4 + 4 + 13 + 4
        guard bytes.count > headerEnd, Array(bytes[12..<16]) == Array("IHDR".utf8) else { return nil }
        // Keyword, null, compression flag 0, method 0, empty language, null, empty translated keyword, null, text.
        var body = Array("XML:com.adobe.xmp".utf8) + [0, 0, 0, 0, 0]
        body += Array(xmp.utf8)
        let type = Array("iTXt".utf8)
        var chunk = bigEndian(UInt32(body.count))
        chunk += type + body
        chunk += bigEndian(crc32(type + body))
        return Data(bytes[..<headerEnd] + chunk + bytes[headerEnd...])
    }

    private static func bigEndian(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
    }

    private static let crcTable: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    // PNG's CRC-32 over a chunk's type and data.
    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in bytes { c = crcTable[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}
