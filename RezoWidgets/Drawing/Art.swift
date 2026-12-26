import CoreGraphics
import CoreImage
import Foundation

// The widgets' pictures, drawn once per refresh: covers with their shading already in them, the vinyl
// disc, the blurred cover behind Now playing. Baked, because in iOS's Clear and Tinted looks only
// pictures keep their colours: shading laid over them would turn white.
// Sizes are in points; everything's drawn at 3 pixels per point.
nonisolated enum Art {
    private static let scale: CGFloat = 3

    // A darkening from top to bottom: black at each place (0 top, 1 bottom) with this opacity.
    typealias Shade = [(at: CGFloat, black: CGFloat)]

    // `cover` filling `size`, darkened by `shade`. `focus`: which part of it to keep when it doesn't
    // fit (0 the top, 0.5 the middle, 1 the bottom), as CSS's object-position.
    static func cover(_ cover: CGImage, size: CGSize, focus: CGFloat = 0.5, shade: Shade = []) -> CGImage? {
        draw(size) { context, box in
            fill(cover, in: box, focus: focus, context)
            guard !shade.isEmpty else { return }
            let colors = shade.map { gray(0, $0.black) } as CFArray
            if let gradient = CGGradient(colorsSpace: rgb, colors: colors, locations: shade.map(\.at)) {
                context.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: 0, y: box.maxY),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
        }
    }

    // `cover` fading away to nothing between `start` and `end` (0 is its top edge, 1 its bottom).
    // At 2 pixels per point: it's wider than the covers are, and the Lyric widget holds many at once.
    static func fading(_ cover: CGImage, size: CGSize, focus: CGFloat, from start: CGFloat, to end: CGFloat) -> CGImage? {
        draw(size, scale: 2) { context, box in
            fill(cover, in: box, focus: focus, context)
            context.setBlendMode(.destinationIn)
            if let gradient = CGGradient(colorsSpace: rgb, colors: [gray(0, 1), gray(0, 0)] as CFArray, locations: [start, end]) {
                context.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: 0, y: box.maxY), options: [.drawsBeforeStartLocation]
                )
            }
        }
    }

    // The cover as a record: round, with grooves, a hole in the middle and a thin bright edge.
    // `unit`: how much bigger than the design this widget is. The picture is a point bigger all
    // round than `diameter`, for the edge.
    static func disc(_ cover: CGImage, diameter: CGFloat, unit: CGFloat) -> CGImage? {
        draw(CGSize(width: diameter + 2, height: diameter + 2)) { context, box in
            let disc = box.insetBy(dx: 1, dy: 1)
            let center = CGPoint(x: box.midX, y: box.midY)
            context.saveGState()
            context.addEllipse(in: disc)
            context.clip()
            fill(cover, in: disc, focus: 0.5, context)
            context.setStrokeColor(gray(0, 0.2))
            context.setLineWidth(0.7 * unit)
            for radius in stride(from: 3.7 * unit, to: diameter / 2, by: 4 * unit) {
                context.strokeEllipse(in: circle(center, radius))
            }
            context.restoreGState()

            let hole = circle(center, diameter * 0.11)
            context.setFillColor(CGColor(colorSpace: rgb, components: [11 / 255, 11 / 255, 12 / 255, 1])!)
            context.fillEllipse(in: hole)
            context.setStrokeColor(gray(1, 0.35))
            context.setLineWidth(1.5 * unit)
            context.strokeEllipse(in: hole.insetBy(dx: 0.75 * unit, dy: 0.75 * unit))

            context.setStrokeColor(gray(1, 0.14))
            context.setLineWidth(1)
            context.strokeEllipse(in: box.insetBy(dx: 0.5, dy: 0.5))
        }
    }

    // `photo` in a circle.
    static func round(_ photo: CGImage, diameter: CGFloat, focus: CGFloat) -> CGImage? {
        draw(CGSize(width: diameter, height: diameter)) { context, box in
            context.addEllipse(in: box)
            context.clip()
            fill(photo, in: box, focus: focus, context)
        }
    }

    // The widget's background: the cover, blurred, richer and darker. The design's own filters:
    // blur(26px) saturate(1.7) brightness(0.5), on a cover reaching 40 points past every edge.
    static func tint(_ cover: CGImage, size: CGSize, unit: CGFloat) -> CGImage? {
        // It's blurred, so it needs few pixels.
        let shrink: CGFloat = 0.5
        let bleed = 40 * unit
        let wide = CGSize(width: size.width + bleed * 2, height: size.height + bleed * 2)
        guard let base = draw(wide, scale: shrink, { context, box in fill(cover, in: box, focus: 0.5, context) }) else { return nil }
        let image = CIImage(cgImage: base)
        let blurred = image.clampedToExtent().applyingGaussianBlur(sigma: 26 * unit * shrink).cropped(to: image.extent)
        // CSS's saturate(s), as the filter spec writes it.
        let s: CGFloat = 1.7
        let rich = blurred
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.213 + 0.787 * s, y: 0.715 - 0.715 * s, z: 0.072 - 0.072 * s, w: 0),
                "inputGVector": CIVector(x: 0.213 - 0.213 * s, y: 0.715 + 0.285 * s, z: 0.072 - 0.072 * s, w: 0),
                "inputBVector": CIVector(x: 0.213 - 0.213 * s, y: 0.715 - 0.715 * s, z: 0.072 + 0.928 * s, w: 0),
            ])
            .applyingFilter("CIColorClamp")
        let dark = rich.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.5, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0.5, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.5, w: 0),
        ])
        let part = image.extent.insetBy(dx: bleed * shrink, dy: bleed * shrink)
        // Without the graphics chip, which iOS doesn't let widgets use in the background; and in the
        // picture's own colour values, as CSS does it.
        let context = CIContext(options: [.useSoftwareRenderer: true, .workingColorSpace: NSNull(), .cacheIntermediates: false])
        return context.createCGImage(dark, from: part, format: .BGRA8, colorSpace: rgb)
    }

    // MARK: - Drawing

    private static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func gray(_ white: CGFloat, _ alpha: CGFloat) -> CGColor {
        CGColor(colorSpace: rgb, components: [white, white, white, alpha])!
    }

    private static func circle(_ center: CGPoint, _ radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    // A picture of `size` points; (0, 0) is its top left corner.
    private static func draw(_ size: CGSize, scale: CGFloat = scale, _ body: (CGContext, CGRect) -> Void) -> CGImage? {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        body(context, CGRect(origin: .zero, size: size))
        return context.makeImage()
    }

    // `image` covering all of `box`, cropped evenly left and right, and by `focus` top and bottom.
    private static func fill(_ image: CGImage, in box: CGRect, focus: CGFloat, _ context: CGContext) {
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let zoom = max(box.width / width, box.height / height)
        let drawn = CGSize(width: width * zoom, height: height * zoom)
        let origin = CGPoint(x: box.minX + (box.width - drawn.width) / 2, y: box.minY + (box.height - drawn.height) * focus)
        context.saveGState()
        context.clip(to: box)
        // Pictures draw bottom up; turn this one over.
        context.translateBy(x: origin.x, y: origin.y + drawn.height)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: drawn))
        context.restoreGState()
    }
}
