import SwiftUI

/// Full-body vector Red Panda mascot in a mood-reactive hoodie.
/// Battery & performance optimized:
/// - Zero offscreen `drawLayer` passes (uses zero-cost `GraphicsContext` value copies).
/// - Calm idle (subtle blink + slow tail sway) runs at 15 fps and pauses in background / Low Power Mode / Reduce Motion.
/// - Tap reactions automatically boost to 60 fps for ~1.0s of buttery squash-and-stretch motion, then drop back to 15 fps.
/// - Strictly static inside WidgetKit (zero `TimelineView` overhead).
struct BudgetMascotView: View {
    let status: BudgetStatus
    var size: CGFloat = 48
    var animated: Bool = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reactionStart: TimeInterval = 0
    @State private var reactionTrigger = 0
    @State private var isReacting = false

    private let reactionDuration: TimeInterval = 1.05

    // Reference-inspired Red Panda palette (safe in both App & WidgetKit).
    private let furMain = Color(red: 0.89, green: 0.37, blue: 0.19)
    private let furDark = Color(red: 0.72, green: 0.25, blue: 0.12)
    private let furHighlight = Color(red: 0.96, green: 0.56, blue: 0.36)
    private let cream = Color(red: 0.96, green: 0.93, blue: 0.82)
    private let pawBrown = Color(red: 0.44, green: 0.22, blue: 0.09)
    private let outline = Color(red: 0.08, green: 0.06, blue: 0.06)
    private let dropBlue = Color(red: 0.29, green: 0.67, blue: 0.98)

    private var hoodieMain: Color {
        switch status {
        case .noGoal: Color(red: 0.37, green: 0.53, blue: 0.76)
        case .onTrack: Color(red: 0.36, green: 0.61, blue: 0.29)
        case .caution: Color(red: 0.90, green: 0.58, blue: 0.17)
        case .over: Color(red: 0.84, green: 0.30, blue: 0.28)
        }
    }

    private var hoodieDark: Color {
        switch status {
        case .noGoal: Color(red: 0.27, green: 0.40, blue: 0.60)
        case .onTrack: Color(red: 0.26, green: 0.47, blue: 0.20)
        case .caution: Color(red: 0.72, green: 0.44, blue: 0.10)
        case .over: Color(red: 0.66, green: 0.20, blue: 0.19)
        }
    }

    private var shouldAnimate: Bool {
        animated
            && scenePhase == .active
            && !reduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    var body: some View {
        Group {
            if animated {
                let frameInterval = isReacting ? (1.0 / 60.0) : (1.0 / 15.0)
                TimelineView(.animation(minimumInterval: frameInterval, paused: !shouldAnimate)) { timeline in
                    pandaCanvas(time: shouldAnimate ? timeline.date.timeIntervalSinceReferenceDate : nil)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard shouldAnimate else { return }
                    let now = Date.timeIntervalSinceReferenceDate
                    reactionStart = now
                    isReacting = true
                    reactionTrigger &+= 1
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(Int(reactionDuration * 1000) + 60))
                        if Date.timeIntervalSinceReferenceDate - reactionStart >= reactionDuration {
                            isReacting = false
                        }
                    }
                }
                .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: reactionTrigger)
            } else {
                pandaCanvas(time: nil)
            }
        }
        .frame(width: size, height: size)
        .drawingGroup(opaque: false)
        .accessibilityLabel(status.label)
    }

    /// Smooth cubic ease-in-out helper for lifelike keyframe motion.
    private func ease(_ x: Double) -> Double {
        let t = max(0, min(1, x))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private func pandaCanvas(time: TimeInterval?) -> some View {
        Canvas(rendersAsynchronously: true) { ctx, canvasSize in
            let s = min(canvasSize.width, canvasSize.height) * 0.78
            let strokeW = max(s * 0.028, 0.85)
            let inkStyle = StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round)

            let t = time ?? 0
            let moodOffset: Double = switch status {
            case .noGoal: 0.0
            case .onTrack: 1.4
            case .caution: 2.9
            case .over: 4.1
            }

            // Active tap reaction progress (0...1), nil when idle.
            let elapsed = time.map { $0 - reactionStart } ?? 99
            let p: Double? = (time != nil && reactionStart > 0 && elapsed >= 0 && elapsed <= reactionDuration)
                ? (elapsed / reactionDuration)
                : nil

            // Calm idle tail sway + delayed blink
            let tailSpeed: Double = status == .onTrack ? 2.1 : (status == .caution ? 1.6 : 1.0)
            let tailBaseWave = time != nil ? sin(t * tailSpeed) : 0
            let tailAmp: Double = status == .onTrack ? 6.0 : (status == .caution ? 3.0 : 2.5)
            let blinkCycle = time != nil ? (t + moodOffset).truncatingRemainder(dividingBy: 5.5) : 1.0
            let isBlinking = time != nil && blinkCycle > 5.34 && status != .over && p == nil

            // Compute smooth lifelike pose parameters for each mood's tap reaction
            var jumpY: CGFloat = 0
            var scaleX: CGFloat = 1
            var scaleY: CGFloat = 1
            var bodyTiltDeg: Double = 0
            var earDeltaDeg: Double = 0
            var tailExtraDeg: Double = 0
            var leftArmRaise: CGFloat = 0   // 0 = relaxed, 1 = raised high
            var rightArmRaise: CGFloat = 0  // 0 = relaxed, 1 = raised high
            var shoulderLift: CGFloat = 0
            var headDrop: CGFloat = 0
            var dropSlide: CGFloat = 0

            if let p {
                switch status {
                case .onTrack:
                    // Joyful squash-and-stretch leap with paws raised & wagging tail!
                    if p < 0.16 {
                        // Anticipation crouch
                        let k = ease(p / 0.16)
                        scaleX = 1 + 0.10 * k
                        scaleY = 1 - 0.10 * k
                    } else if p < 0.56 {
                        // High joyful jump arc
                        let arc = sin(((p - 0.16) / 0.40) * .pi)
                        jumpY = -CGFloat(arc) * s * 0.19
                        scaleX = 1 - 0.06 * arc
                        scaleY = 1 + 0.08 * arc
                        leftArmRaise = CGFloat(arc)
                        rightArmRaise = CGFloat(arc)
                        earDeltaDeg = -arc * 8
                        tailExtraDeg = sin((p - 0.16) / 0.40 * .pi * 3) * 16
                    } else if p < 0.76 {
                        // Soft bouncy landing squash
                        let k = sin(((p - 0.56) / 0.20) * .pi)
                        scaleX = 1 + 0.09 * k
                        scaleY = 1 - 0.08 * k
                        leftArmRaise = CGFloat(0.25 * (1 - k))
                        rightArmRaise = CGFloat(0.25 * (1 - k))
                        tailExtraDeg = sin(p * .pi * 4) * 8
                    } else {
                        // Happy little second hop
                        let arc = sin(((p - 0.76) / 0.24) * .pi)
                        jumpY = -CGFloat(arc) * s * 0.075
                        tailExtraDeg = arc * 10
                        leftArmRaise = CGFloat(arc * 0.45)
                        rightArmRaise = CGFloat(arc * 0.45)
                    }

                case .caution:
                    // Tensed gulp / cautious shoulder shrug + gentle lean + sliding sweat drop (zero jitter!)
                    let swell = sin(p * .pi)
                    shoulderLift = -CGFloat(swell) * s * 0.032
                    scaleX = 1 + 0.03 * swell
                    scaleY = 1 - 0.04 * swell
                    bodyTiltDeg = sin(p * .pi * 2) * 3.8 * (1 - p * 0.35)
                    earDeltaDeg = swell * 9
                    tailExtraDeg = -swell * 10
                    dropSlide = CGFloat(ease(p)) * s * 0.065

                case .over:
                    // Gentle deep sad sigh: soft inhale lift → heavy exhale slump + rolling tear
                    if p < 0.30 {
                        let inhale = ease(p / 0.30)
                        scaleY = 1 + 0.04 * inhale
                        scaleX = 1 - 0.02 * inhale
                        shoulderLift = -CGFloat(inhale) * s * 0.022
                        earDeltaDeg = -inhale * 3
                    } else {
                        let exhale = sin(((p - 0.30) / 0.70) * .pi)
                        scaleY = 1 - 0.07 * exhale
                        scaleX = 1 + 0.05 * exhale
                        headDrop = CGFloat(exhale) * s * 0.038
                        earDeltaDeg = exhale * 11
                        tailExtraDeg = exhale * 12
                        dropSlide = CGFloat(ease((p - 0.30) / 0.70)) * s * 0.075
                    }

                case .noGoal:
                    // Friendly curious wave + slight head tilt
                    let env = sin(p * .pi)
                    rightArmRaise = CGFloat(env) * 0.95
                    bodyTiltDeg = env * -5.0
                    earDeltaDeg = -env * 5.0
                    tailExtraDeg = sin(p * .pi * 2) * 9.0
                    jumpY = -CGFloat(env) * s * 0.03
                }
            }

            let earTilt: Double = (status == .over ? 14 : (status == .caution ? 6 : 0)) + earDeltaDeg
            let cx = canvasSize.width * 0.43
            let baseY = canvasSize.height * 0.89

            // Anchored ground shadow (shrinks softly while airborne during happy jump)
            let shadowScale = max(0.62, 1.0 + jumpY / (s * 0.55))
            ctx.fill(
                Path(ellipseIn: CGRect(
                    x: cx - s * 0.25 * shadowScale,
                    y: baseY - s * 0.035,
                    width: s * 0.50 * shadowScale,
                    height: s * 0.065 * shadowScale
                )),
                with: .color(outline.opacity(0.11 * Double(shadowScale)))
            )

            // Apply squash-and-stretch + jump + gentle tilt around the panda's feet
            ctx.translateBy(x: cx, y: baseY + jumpY)
            ctx.rotate(by: .degrees(bodyTiltDeg))
            ctx.scaleBy(x: scaleX, y: scaleY)
            ctx.translateBy(x: -cx, y: -baseY)

            // MARK: 1. Striped Fluffy Tail
            do {
                var layer = ctx
                let pivot = CGPoint(x: cx + s * 0.14, y: baseY - s * 0.20)
                let baseAngle: Double = status == .over ? 24 : (status == .caution ? 8 : -10)
                layer.translateBy(x: pivot.x, y: pivot.y)
                layer.rotate(by: .degrees(baseAngle + tailBaseWave * tailAmp + tailExtraDeg))

                var tail = Path()
                tail.move(to: CGPoint(x: 0, y: s * 0.06))
                tail.addCurve(to: CGPoint(x: s * 0.30, y: -s * 0.20),
                              control1: CGPoint(x: s * 0.18, y: s * 0.10),
                              control2: CGPoint(x: s * 0.29, y: -s * 0.02))
                tail.addCurve(to: CGPoint(x: s * 0.02, y: -s * 0.07),
                              control1: CGPoint(x: s * 0.28, y: -s * 0.31),
                              control2: CGPoint(x: s * 0.10, y: -s * 0.22))
                tail.closeSubpath()

                layer.fill(tail, with: .color(furMain))
                var clipped = layer
                clipped.clip(to: tail)
                for idx in 0..<4 {
                    let ox = s * (0.04 + CGFloat(idx) * 0.07)
                    let stripe = Path(CGRect(x: ox, y: -s * 0.35, width: s * 0.036, height: s * 0.50))
                        .applying(CGAffineTransform(rotationAngle: -0.35))
                    clipped.fill(stripe, with: .color(pawBrown))
                }
                clipped.fill(
                    Path(ellipseIn: CGRect(x: s * 0.14, y: -s * 0.24, width: s * 0.12, height: s * 0.045)),
                    with: .color(furHighlight.opacity(0.65))
                )
                layer.stroke(tail, with: .color(outline), style: inkStyle)
            }

            // MARK: 2. Stubby Brown Legs & Feet
            let legY = baseY - s * 0.21
            let hipPath = Path(ellipseIn: CGRect(x: cx - s * 0.145, y: legY - s * 0.02, width: s * 0.29, height: s * 0.11))
            ctx.fill(hipPath, with: .color(furMain))
            ctx.stroke(hipPath, with: .color(outline), style: StrokeStyle(lineWidth: strokeW * 0.75))

            for lx in [cx - s * 0.175, cx + s * 0.04] {
                let leg = Path(roundedRect: CGRect(x: lx, y: legY, width: s * 0.135, height: s * 0.18), cornerRadius: s * 0.045)
                ctx.fill(leg, with: .color(pawBrown))
                ctx.stroke(leg, with: .color(outline), style: inkStyle)
            }
            for fx in [cx - s * 0.20, cx + s * 0.045] {
                let foot = Path(roundedRect: CGRect(x: fx, y: baseY - s * 0.065, width: s * 0.155, height: s * 0.065), cornerRadius: s * 0.032)
                ctx.fill(foot, with: .color(pawBrown))
                ctx.stroke(foot, with: .color(outline), style: inkStyle)
            }

            // MARK: 3. Arms & Paws (smooth raise/wave on tap)
            let bodyTopY = baseY - s * 0.45 + shoulderLift
            let baseArmOffsetY: CGFloat = status == .onTrack ? s * 0.16 : s * 0.22
            let waveWiggle: CGFloat = (p != nil && status == .noGoal) ? CGFloat(sin((p ?? 0) * .pi * 4)) * s * 0.035 : 0
            drawArm(ctx: &ctx,
                    shoulder: CGPoint(x: cx - s * 0.17, y: bodyTopY + s * 0.06),
                    hand: CGPoint(x: cx - s * 0.255 - leftArmRaise * s * 0.055,
                                  y: bodyTopY + baseArmOffsetY - leftArmRaise * s * 0.25),
                    s: s, strokeW: strokeW)
            drawArm(ctx: &ctx,
                    shoulder: CGPoint(x: cx + s * 0.17, y: bodyTopY + s * 0.06),
                    hand: CGPoint(x: cx + s * 0.255 + rightArmRaise * s * 0.055 + waveWiggle,
                                  y: bodyTopY + baseArmOffsetY - rightArmRaise * s * 0.25),
                    s: s, strokeW: strokeW)

            // MARK: 4. Cozy Hoodie Torso
            let torsoW = s * 0.41
            let torsoH = s * 0.28
            let torsoPath = Path(roundedRect: CGRect(x: cx - torsoW * 0.5, y: bodyTopY, width: torsoW, height: torsoH), cornerRadius: s * 0.09)
            ctx.fill(torsoPath, with: .color(hoodieMain))

            let hemPath = Path(roundedRect: CGRect(x: cx - torsoW * 0.48, y: bodyTopY + torsoH - s * 0.05, width: torsoW * 0.96, height: s * 0.05), cornerRadius: s * 0.024)
            ctx.fill(hemPath, with: .color(hoodieDark))
            ctx.stroke(hemPath, with: .color(outline), style: StrokeStyle(lineWidth: strokeW * 0.7))

            let pocketPath = Path(roundedRect: CGRect(x: cx - s * 0.115, y: bodyTopY + torsoH * 0.44, width: s * 0.23, height: s * 0.10), cornerRadius: s * 0.032)
            ctx.fill(pocketPath, with: .color(hoodieDark.opacity(0.65)))
            ctx.stroke(pocketPath, with: .color(outline), style: StrokeStyle(lineWidth: strokeW * 0.65))

            let collarPath = Path(roundedRect: CGRect(x: cx - s * 0.21, y: bodyTopY - s * 0.035, width: s * 0.42, height: s * 0.10), cornerRadius: s * 0.05)
            ctx.fill(collarPath, with: .color(hoodieDark))
            ctx.stroke(collarPath, with: .color(outline), style: inkStyle)

            ctx.stroke(torsoPath, with: .color(outline), style: inkStyle)

            for sign: CGFloat in [-1, 1] {
                var cord = Path()
                cord.move(to: CGPoint(x: cx + sign * s * 0.048, y: bodyTopY + s * 0.035))
                cord.addLine(to: CGPoint(x: cx + sign * s * 0.052, y: bodyTopY + s * 0.125))
                ctx.stroke(cord, with: .color(outline), style: StrokeStyle(lineWidth: strokeW * 0.75, lineCap: .round))
                let knot = Path(ellipseIn: CGRect(x: cx + sign * s * 0.052 - s * 0.016, y: bodyTopY + s * 0.12, width: s * 0.032, height: s * 0.032))
                ctx.fill(knot, with: .color(hoodieMain))
                ctx.stroke(knot, with: .color(outline), style: StrokeStyle(lineWidth: strokeW * 0.55))
            }

            // MARK: 5. Ears
            let headCenterY = bodyTopY - s * 0.20 + headDrop
            drawEar(ctx: &ctx, cx: cx - s * 0.19, cy: headCenterY - s * 0.17, side: -1, droopDeg: earTilt, s: s, ink: inkStyle)
            drawEar(ctx: &ctx, cx: cx + s * 0.19, cy: headCenterY - s * 0.17, side: 1, droopDeg: earTilt, s: s, ink: inkStyle)

            // MARK: 6. Head
            let headW = s * 0.56
            let headH = s * 0.46
            let headPath = Path(roundedRect: CGRect(x: cx - headW * 0.5, y: headCenterY - headH * 0.5, width: headW, height: headH), cornerRadius: s * 0.23)
            ctx.fill(headPath, with: .color(furMain))

            var headClip = ctx
            headClip.clip(to: headPath)
            headClip.fill(Path(ellipseIn: CGRect(x: cx - s * 0.24, y: headCenterY + s * 0.01, width: s * 0.11, height: s * 0.24)), with: .color(cream))
            headClip.fill(Path(ellipseIn: CGRect(x: cx + s * 0.13, y: headCenterY + s * 0.01, width: s * 0.11, height: s * 0.24)), with: .color(cream))
            headClip.fill(Path(ellipseIn: CGRect(x: cx - s * 0.16, y: headCenterY + s * 0.08, width: s * 0.32, height: s * 0.16)), with: .color(furDark.opacity(0.22)))
            ctx.stroke(headPath, with: .color(outline), style: inkStyle)

            for sign: CGFloat in [-1, 1] {
                var tuft = Path()
                tuft.move(to: CGPoint(x: cx + sign * (headW * 0.46), y: headCenterY + s * 0.01))
                tuft.addLine(to: CGPoint(x: cx + sign * (headW * 0.55), y: headCenterY + s * 0.075))
                tuft.addLine(to: CGPoint(x: cx + sign * (headW * 0.44), y: headCenterY + s * 0.115))
                tuft.closeSubpath()
                ctx.fill(tuft, with: .color(furMain))
                ctx.stroke(tuft, with: .color(outline), style: StrokeStyle(lineWidth: strokeW * 0.85, lineJoin: .round))
            }

            let dotW = s * 0.068
            let dotH = s * 0.036
            ctx.fill(Path(ellipseIn: CGRect(x: cx - s * 0.145, y: headCenterY - s * 0.165, width: dotW, height: dotH)), with: .color(cream))
            ctx.fill(Path(ellipseIn: CGRect(x: cx + s * 0.077, y: headCenterY - s * 0.165, width: dotW, height: dotH)), with: .color(cream))

            let browY = headCenterY - s * 0.085
            let browTilt: Double = status == .caution ? -18 : (status == .over ? -24 : (status == .onTrack ? 12 : 0))
            for sign: Double in [-1, 1] {
                var bLayer = ctx
                bLayer.translateBy(x: cx + CGFloat(sign) * s * 0.10, y: browY)
                bLayer.rotate(by: .degrees(sign * browTilt))
                bLayer.fill(Path(ellipseIn: CGRect(x: -s * 0.045, y: -s * 0.024, width: s * 0.09, height: s * 0.048)), with: .color(cream))
            }

            // MARK: 7. Eyes, Nose & Mouth
            let eyeY = headCenterY + s * 0.015
            let eyeXOff = s * 0.115
            let isHappySquint = status == .onTrack && p != nil && (p ?? 0) > 0.16 && (p ?? 0) < 0.72

            if isHappySquint {
                // Bright happy curved eyes during the jump!
                let happyStyle = StrokeStyle(lineWidth: strokeW * 1.2, lineCap: .round)
                for sign: CGFloat in [-1, 1] {
                    let ex = cx + sign * eyeXOff
                    var arc = Path()
                    arc.move(to: CGPoint(x: ex - s * 0.048, y: eyeY + s * 0.01))
                    arc.addQuadCurve(to: CGPoint(x: ex + s * 0.048, y: eyeY + s * 0.01), control: CGPoint(x: ex, y: eyeY - s * 0.055))
                    ctx.stroke(arc, with: .color(outline), style: happyStyle)
                }
            } else if isBlinking {
                let lidStyle = StrokeStyle(lineWidth: strokeW * 1.15, lineCap: .round)
                for sign: CGFloat in [-1, 1] {
                    let ex = cx + sign * eyeXOff
                    var lid = Path()
                    lid.move(to: CGPoint(x: ex - s * 0.042, y: eyeY))
                    lid.addQuadCurve(to: CGPoint(x: ex + s * 0.042, y: eyeY), control: CGPoint(x: ex, y: eyeY + s * 0.02))
                    ctx.stroke(lid, with: .color(outline), style: lidStyle)
                }
            } else {
                let eyeR = s * 0.048
                let glintR = eyeR * 0.42
                for sign: CGFloat in [-1, 1] {
                    let ex = cx + sign * eyeXOff
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - eyeR, y: eyeY - eyeR, width: eyeR * 2, height: eyeR * 2)), with: .color(outline))
                    ctx.fill(Path(ellipseIn: CGRect(x: ex - eyeR * 0.48, y: eyeY - eyeR * 0.56, width: glintR * 2, height: glintR * 2)), with: .color(.white))
                }
            }

            // Nose
            ctx.fill(Path(ellipseIn: CGRect(x: cx - s * 0.036, y: headCenterY + s * 0.055, width: s * 0.072, height: s * 0.048)), with: .color(outline))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - s * 0.018, y: headCenterY + s * 0.062, width: s * 0.026, height: s * 0.015)), with: .color(.white.opacity(0.85)))

            // Mouth by mood
            let mStyle = StrokeStyle(lineWidth: max(strokeW * 0.9, 1.0), lineCap: .round, lineJoin: .round)
            let my = headCenterY + s * 0.11
            switch status {
            case .noGoal, .onTrack:
                var m = Path()
                m.move(to: CGPoint(x: cx - s * 0.058, y: my))
                m.addQuadCurve(to: CGPoint(x: cx, y: my + s * 0.015), control: CGPoint(x: cx - s * 0.032, y: my + s * 0.048))
                m.addQuadCurve(to: CGPoint(x: cx + s * 0.058, y: my), control: CGPoint(x: cx + s * 0.032, y: my + s * 0.048))
                ctx.stroke(m, with: .color(outline), style: mStyle)
            case .caution:
                var m = Path()
                m.move(to: CGPoint(x: cx - s * 0.055, y: my + s * 0.022))
                m.addCurve(to: CGPoint(x: cx + s * 0.055, y: my + s * 0.022),
                           control1: CGPoint(x: cx - s * 0.02, y: my - s * 0.01),
                           control2: CGPoint(x: cx + s * 0.02, y: my + s * 0.05))
                ctx.stroke(m, with: .color(outline), style: mStyle)
                drawDrop(ctx: &ctx, x: cx + s * 0.255, y: headCenterY - s * 0.08 + dropSlide, r: s * 0.05)
            case .over:
                var m = Path()
                m.move(to: CGPoint(x: cx - s * 0.055, y: my + s * 0.045))
                m.addQuadCurve(to: CGPoint(x: cx + s * 0.055, y: my + s * 0.045), control: CGPoint(x: cx, y: my - s * 0.008))
                ctx.stroke(m, with: .color(outline), style: mStyle)
                drawDrop(ctx: &ctx, x: cx - eyeXOff - s * 0.015, y: eyeY + s * 0.095 + dropSlide, r: s * 0.042)
            }
        }
    }

    private func drawEar(ctx: inout GraphicsContext, cx: CGFloat, cy: CGFloat, side: CGFloat,
                         droopDeg: Double, s: CGFloat, ink: StrokeStyle) {
        var layer = ctx
        layer.translateBy(x: cx, y: cy)
        layer.rotate(by: .degrees(Double(side) * droopDeg))

        var outer = Path()
        outer.move(to: CGPoint(x: -side * s * 0.11, y: s * 0.08))
        outer.addQuadCurve(to: CGPoint(x: side * s * 0.07, y: -s * 0.11), control: CGPoint(x: side * s * 0.01, y: -s * 0.12))
        outer.addQuadCurve(to: CGPoint(x: side * s * 0.10, y: s * 0.10), control: CGPoint(x: side * s * 0.12, y: -s * 0.02))
        outer.closeSubpath()
        layer.fill(outer, with: .color(furMain))

        var inner = Path()
        inner.move(to: CGPoint(x: -side * s * 0.06, y: s * 0.06))
        inner.addQuadCurve(to: CGPoint(x: side * s * 0.045, y: -s * 0.06), control: CGPoint(x: side * s * 0.01, y: -s * 0.065))
        inner.addQuadCurve(to: CGPoint(x: side * s * 0.055, y: s * 0.065), control: CGPoint(x: side * s * 0.07, y: 0))
        inner.closeSubpath()
        layer.fill(inner, with: .color(cream))

        layer.stroke(outer, with: .color(outline), style: ink)
    }

    private func drawArm(ctx: inout GraphicsContext, shoulder: CGPoint, hand: CGPoint,
                         s: CGFloat, strokeW: CGFloat) {
        let armW = s * 0.105
        var p = Path()
        p.move(to: shoulder)
        p.addLine(to: hand)
        ctx.stroke(p, with: .color(outline), style: StrokeStyle(lineWidth: armW + strokeW * 1.9, lineCap: .round))
        ctx.stroke(p, with: .color(hoodieMain), style: StrokeStyle(lineWidth: armW, lineCap: .round))
        let pawR = s * 0.05
        let pawPath = Path(ellipseIn: CGRect(x: hand.x - pawR, y: hand.y - pawR * 0.7, width: pawR * 2, height: pawR * 1.8))
        ctx.fill(pawPath, with: .color(pawBrown))
        ctx.stroke(pawPath, with: .color(outline), style: StrokeStyle(lineWidth: strokeW * 0.85))
    }

    private func drawDrop(ctx: inout GraphicsContext, x: CGFloat, y: CGFloat, r: CGFloat) {
        var d = Path()
        d.move(to: CGPoint(x: x, y: y - r))
        d.addQuadCurve(to: CGPoint(x: x, y: y + r * 0.75), control: CGPoint(x: x + r * 0.9, y: y + r * 0.55))
        d.addQuadCurve(to: CGPoint(x: x, y: y - r), control: CGPoint(x: x - r * 0.9, y: y + r * 0.55))
        ctx.fill(d, with: .color(dropBlue))
        ctx.stroke(d, with: .color(outline.opacity(0.6)), style: StrokeStyle(lineWidth: max(r * 0.14, 0.6)))
    }
}
