import Foundation
import SwiftUI

// Lyric cards (design handoff 40a–40j, as rezo-web's components/lyricCards builds them): 1–4 lines
// of a song as a story-format image, in one of ten styles, each themed from the cover's colour.
// Cards are laid out at preview size (360 × 640 points) and saved at 3× (1080 × 1920 pixels).
enum LyricCards {
    static let width: CGFloat = 360
    static let height: CGFloat = 640
    static let exportScale: CGFloat = 3
    static let maxLines = 4
}

// A line of the song's timed lyrics, as the card rules read it.
nonisolated struct SungLine {
    let text: String
    let startMs: Double
}

// One line a card can quote: its place among the song's cleaned lines, and when it's sung.
nonisolated struct CardLine: Hashable {
    let i: Int
    let ms: Double
    let text: String
}

// The song a card is about.
struct CardSong {
    let id: String
    let title: String
    let artist: String
    // The cover, 1200px across (the full-bleed styles need it that big); nil until it loads.
    let art: CGImage?
    let durationMs: Double
    // Every line the picker offers, in song order (Synced shows the ones around the picks).
    let lines: [CardLine]

    // The title without bracketed parts: "Save Your Tears (Remix)" → "Save Your Tears".
    var shortTitle: String { CardText.shortTitle(title) }

    // How far into the song `ms` is, 0–1.
    func through(_ ms: Double) -> Double {
        durationMs > 0 ? min(1, max(0, ms / durationMs)) : 0
    }
}

// The cover's hue (oklch's h) and the chroma the cards use. Every card colour is tone(L, c).
struct Tone: Equatable {
    var h: Double
    var c: Double

    static let fallback = Tone(h: 12, c: 0.13)

    // oklch(L c h); `c` defaults to the tone's own chroma.
    func callAsFunction(_ lightness: Double, _ chroma: Double? = nil) -> Color {
        Color(oklch: lightness, chroma ?? c, h)
    }
}

// The ten styles, in the handoff's order. The id is what's remembered as the last one used.
enum CardStyle: String, CaseIterable, Identifiable {
    case blur = "40a"
    case synced = "40b"
    case poster = "40c"
    case quote = "40d"
    case polaroid = "40e"
    case timecode = "40f"
    case wave = "40g"
    case halftone = "40h"
    case bubbles = "40i"
    case stack = "40j"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .blur: "Blur"
        case .synced: "Synced"
        case .poster: "Poster"
        case .quote: "Quote"
        case .polaroid: "Polaroid"
        case .timecode: "Timecode"
        case .wave: "Wave"
        case .halftone: "Halftone"
        case .bubbles: "Bubbles"
        case .stack: "Stack"
        }
    }
}

// The text rules the cards share with rezo-web (components/lyricCards/card.ts and the store's
// songs.ts), so the same song offers the same lines on both.
nonisolated enum CardText {
    // Bracketed parts: "(Remix)", "[Chorus]", "(ooh)".
    private static let bracketed = try! Regex(#"\s*[(\[][^)\]]*[)\]]"#)
    private static let bracketedSpaced = try! Regex(#"\s*[(\[][^)\]]*[)\]]\s*"#)
    private static let spaces = try! Regex(#"\s+"#)
    private static let word = try! Regex(#"[\p{L}\p{N}']+"#)

    // Words that, on their own, make an ad-lib rather than a lyric.
    private static let adLibs: Set<String> = [
        "ah", "aah", "ay", "ayy", "da", "doo", "eh", "ha", "hey", "hmm", "la", "mm", "mmm", "na", "nah", "oh", "ohh",
        "ooh", "oooh", "uh", "woah", "whoa", "wow", "yeah", "yeh", "yo",
    ]

    static func shortTitle(_ title: String) -> String {
        let short = title.replacing(bracketedSpaced, with: " ").replacing(spaces, with: " ")
            .trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? title : short
    }

    // 45723 → "0:45".
    static func timestamp(_ ms: Double) -> String {
        let seconds = max(0, Int((ms / 1000).rounded(.down)))
        return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().matches(of: word).map { String($0.output[0].substring ?? "") }
    }

    // The lines a card can quote, from the timed lyrics: backing vocals in brackets removed,
    // ad-lib-only lines and lines under 3 words dropped, each line once (where it's first sung).
    static func cardLines(_ lyrics: [SungLine]) -> [CardLine] {
        var lines: [CardLine] = []
        var seen: Set<String> = []
        for line in lyrics {
            let text = line.text.replacing(bracketed, with: "").replacing(spaces, with: " ")
                .trimmingCharacters(in: .whitespaces)
            let lineWords = words(text)
            if lineWords.count < 3 || lineWords.allSatisfy(adLibs.contains) { continue }
            let key = lineWords.joined(separator: " ")
            if !seen.insert(key).inserted { continue }
            lines.append(CardLine(i: lines.count, ms: line.startMs, text: text))
        }
        return lines
    }

    // The matching key for a line: its words, lower-cased, without bracketed parts.
    private static func lineKey(_ text: String) -> String {
        words(text.replacing(bracketed, with: "")).joined(separator: " ")
    }

    // The card line for what's sung at `ms` (a repeated chorus maps to where it's first sung),
    // else the last one sung before it, else the first. -1 when there are none.
    static func lineAt(_ ms: Double, lyrics: [SungLine], lines: [CardLine]) -> Int {
        guard !lines.isEmpty else { return -1 }
        var current: SungLine?
        for line in lyrics {
            if line.startMs > ms { break }
            if !line.text.trimmingCharacters(in: .whitespaces).isEmpty { current = line }
        }
        if let current {
            let key = lineKey(current.text)
            if let match = lines.first(where: { lineKey($0.text) == key }) { return match.i }
        }
        return lines.last { $0.ms <= ms }?.i ?? 0
    }

    // Numbers in [0, 1) that are the same for the same seed (the waveform's bar heights). The
    // same numbers as rezo-web's seededRandom: FNV-1a, then xorshift, in 32 bits.
    static func seededRandom(_ seed: String) -> () -> Double {
        var h: UInt32 = 2_166_136_261
        for scalar in seed.unicodeScalars {
            h = (h ^ UInt32(String(scalar).utf16.first ?? 0)) &* 16_777_619
        }
        return {
            h ^= h << 13
            h ^= h >> 17
            h ^= h << 5
            return Double(h % 1000) / 1000
        }
    }
}
