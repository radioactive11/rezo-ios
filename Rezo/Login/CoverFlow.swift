import SwiftUI

// The login screen's 3D cover carousel: the current album faces you, and two on each side turn
// towards it. The covers follow your finger as you swipe and glide to the nearest album when you
// let go (a quick flick goes further); tapping a side cover brings it to the middle. It doesn't
// move on its own. Purely decorative: it never plays audio. Based on rezo-web's landing CoverFlow.
struct CoverFlow: View {
    let records: [FeaturedRecord]
    let size: CGFloat
    @Binding var index: Int

    @Environment(\.displayScale) private var displayScale
    // How far a finger has dragged the covers, in cover steps (positive: to the right).
    @State private var drag: CGFloat = 0
    // Counts swipes and taps, for the haptic tick on each.
    @State private var manualSteps = 0

    // A finger moving this far moves the covers one step: the gap from the centre to the first
    // side cover.
    private var stepWidth: CGFloat { size * 0.62 }

    var body: some View {
        ZStack {
            ForEach(records.indices, id: \.self) { k in
                // Where this cover is right now, in steps from the centre (between whole steps
                // while dragging).
                let position = CGFloat(ringOffset(k)) + drag
                let distance = abs(position)
                cover(records[k], isCurrent: k == index, distance: distance)
                    .frame(width: size, height: size)
                    .modifier(FlowPlacement(position: position, coverSize: size))
                    // Two on each side show; the next ones fade in as they slide into view.
                    .opacity(min(max(3 - distance, 0), 1))
                    .zIndex(10 - distance)
                    .allowsHitTesting(distance <= 2.5)
                    .onTapGesture {
                        if k != index { step(to: k) }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: size)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    drag = value.translation.width / stepWidth
                }
                .onEnded { value in
                    settle(carried: value.predictedEndTranslation.width / stepWidth)
                }
        )
        .sensoryFeedback(.selection, trigger: manualSteps)
        // VoiceOver reads it as one control: swipe up or down to step through the albums.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Featured albums")
        .accessibilityValue("\(records[index].title) by \(records[index].artist), \(index + 1) of \(records.count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(to: index + 1)
            case .decrement: step(to: index - 1)
            @unknown default: break
            }
        }
    }

    @ViewBuilder
    private func cover(_ record: FeaturedRecord, isCurrent: Bool, distance: CGFloat) -> some View {
        Group {
            if isCurrent {
                LiveCover(record: record, size: size)
            } else {
                CoverImage(record: record, pixels: Int(size * displayScale))
                    .frame(width: size, height: size)
                    .clipShape(.rect(cornerRadius: 8))
            }
        }
        // Darker the further out it is.
        .overlay(.black.opacity(dimming(distance)))
        .clipShape(.rect(cornerRadius: 8 * unit))
        // The centre cover's shadow (0 30 60 −10 black 70% in the design).
        .shadow(color: .black.opacity(distance < 0.5 ? 0.7 : 0), radius: 30 * unit, y: 30 * unit)
        // Drawn over the shadow, as on the web, so the shadow doesn't darken it.
        .overlay(alignment: .top) { reflection(record, distance: distance) }
    }

    // A flipped copy 10pt below the cover, fading from 20% to nothing over its top 38%.
    private func reflection(_ record: FeaturedRecord, distance: CGFloat) -> some View {
        CoverImage(record: record, pixels: Int(size * displayScale))
            .frame(width: size, height: size)
            .overlay(.black.opacity(dimming(distance)))
            .clipShape(.rect(cornerRadius: 8 * unit))
            .scaleEffect(y: -1)
            .mask {
                LinearGradient(
                    stops: [.init(color: .white.opacity(0.2), location: 0), .init(color: .clear, location: 0.38)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .offset(y: size + 10 * unit)
            .allowsHitTesting(false)
    }

    // The design's covers are 204pt; its other measurements grow and shrink with them.
    private var unit: CGFloat { size / 204 }

    // The design's dimming: none in the middle, 35% one step out, 60% two out.
    private func dimming(_ distance: CGFloat) -> Double {
        Double(distance <= 1 ? distance * 0.35 : min(0.35 + (distance - 1) * 0.25, 0.6))
    }

    // After a swipe: glide to where the flick would carry the covers (`carried` steps), to the
    // nearest whole step and at most three at a time.
    private func settle(carried: CGFloat) {
        let steps = min(max(Int((-carried).rounded()), -3), 3)
        withAnimation(.spring(duration: 0.55, bounce: 0.12)) {
            index = wrap(index + steps)
            drag = 0
        }
        if steps != 0 { manualSteps += 1 }
    }

    private func step(to k: Int) {
        withAnimation(.rezo(0.9)) {
            index = wrap(k)
        }
        manualSteps += 1
    }

    private func wrap(_ i: Int) -> Int {
        ((i % records.count) + records.count) % records.count
    }

    // How far item k is from the current one round the ring, the short way (negative = left).
    private func ringOffset(_ k: Int) -> Int {
        let d = wrap(k - index)
        return d > records.count / 2 ? d - records.count : d
    }
}

// Where a cover sits at `position` steps from the centre (the design's table, and smoothly in
// between while dragging). Side covers slide out, sink back 110pt per step and turn 50° to face
// the middle; further ones carry on off screen. Measured for 204pt covers and scaled with them.
private struct FlowPlacement: GeometryEffect {
    // The same three moves as the web's CSS: translateX, translateZ, rotateY (in degrees).
    var x: CGFloat
    var z: CGFloat
    var angle: CGFloat
    // How far away the viewer is (the design's CSS perspective, 900pt for 204pt covers).
    let eye: CGFloat

    init(position: CGFloat, coverSize size: CGFloat) {
        let unit = size / 204
        let distance = abs(position)
        let side: CGFloat = position < 0 ? -1 : 1
        // How far out, in cover widths: 0.62 for the first step, 0.36 more for the second, then
        // on to 500pt away.
        let parked = 500 / 204.0
        let out: CGFloat = switch distance {
        case ..<1: distance * 0.62
        case ..<2: 0.62 + (distance - 1) * 0.36
        case ..<3: 0.98 + (distance - 2) * (parked - 0.98)
        default: parked
        }
        x = side * out * size
        z = -min(distance, 3) * 110 * unit
        angle = -50 * min(max(position, -1), 1)
        eye = 900 * unit
    }

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(x, AnimatablePair(z, angle)) }
        set {
            x = newValue.first
            z = newValue.second.first
            angle = newValue.second.second
        }
    }

    // Turn the cover about its centre, move it, then look at it from `eye` away (CSS
    // perspective), so further covers shrink and lean exactly as in the design.
    func effectValue(size: CGSize) -> ProjectionTransform {
        let radians = angle * .pi / 180
        var turn = CATransform3DIdentity
        turn.m11 = cos(radians)
        turn.m13 = -sin(radians)
        turn.m31 = sin(radians)
        turn.m33 = cos(radians)

        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / eye

        var transform = CATransform3DMakeTranslation(-size.width / 2, -size.height / 2, 0)
        transform = CATransform3DConcat(transform, turn)
        transform = CATransform3DConcat(transform, CATransform3DMakeTranslation(x, 0, z))
        transform = CATransform3DConcat(transform, perspective)
        transform = CATransform3DConcat(transform, CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0))
        return ProjectionTransform(transform)
    }
}
