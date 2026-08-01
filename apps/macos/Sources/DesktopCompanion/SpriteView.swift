import AppKit
import QuartzCore

enum SpriteState: Int, CaseIterable {
    case idle = 0
    case focus = 1
    case warn = 2
    case reward = 3
    case noteCapture = 4
}

private enum SpriteSheetLayout {
    static let columns = 4
    static let rows = 4
    static let frameInterval: TimeInterval = 0.42

    // Ping-pong avoids the hard jump from the last frame back to the first.
    static let frameSequence = [0, 1, 2, 3, 2, 1]

}

final class SpriteView: NSView {
    var onDoubleClick: (() -> Void)?
    var onRightClick: (() -> Void)?

    private var sheet: NSImage
    private var noteCaptureImage: NSImage
    private var horizontalAnchors: [[CGFloat]]
    private var bottomBleedClip: [CGFloat]
    private var sequenceIndex = 0
    private var timer: Timer?
    private var mouseDownLocation: NSPoint?
    private var windowOriginAtMouseDown: NSPoint?
    private var didDrag = false
    private var captureFeedbackLayer: CATextLayer?
    private var noteCaptureActive = false
    private(set) var spriteState: SpriteState = .idle

    init(
        frame frameRect: NSRect,
        sheet: NSImage,
        noteCaptureImage: NSImage,
        horizontalAnchors: [[CGFloat]],
        bottomBleedClip: [CGFloat]
    ) {
        self.sheet = sheet
        self.noteCaptureImage = noteCaptureImage
        self.horizontalAnchors = horizontalAnchors
        self.bottomBleedClip = bottomBleedClip
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        startAnimating()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownLocation = NSEvent.mouseLocation
        windowOriginAtMouseDown = window?.frame.origin
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard
            let window,
            let start = mouseDownLocation,
            let origin = windowOriginAtMouseDown
        else { return }
        let current = NSEvent.mouseLocation
        let delta = NSPoint(x: current.x - start.x, y: current.y - start.y)
        if hypot(delta.x, delta.y) >= 4 {
            didDrag = true
        }
        window.setFrameOrigin(
            NSPoint(x: origin.x + delta.x, y: origin.y + delta.y)
        )
    }

    override func mouseUp(with event: NSEvent) {
        if !didDrag && event.clickCount >= 2 {
            onDoubleClick?()
        }
        mouseDownLocation = nil
        windowOriginAtMouseDown = nil
        didDrag = false
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    func setState(_ state: SpriteState) {
        if noteCaptureActive && state != .noteCapture { return }
        guard spriteState != state else { return }
        spriteState = state
        sequenceIndex = 0
        needsDisplay = true
    }

    func setSpriteSheet(
        _ sheet: NSImage,
        noteCaptureImage: NSImage,
        horizontalAnchors: [[CGFloat]],
        bottomBleedClip: [CGFloat]
    ) {
        self.sheet = sheet
        self.noteCaptureImage = noteCaptureImage
        self.horizontalAnchors = horizontalAnchors
        self.bottomBleedClip = bottomBleedClip
        sequenceIndex = 0
        needsDisplay = true
    }

    func playCompletionAnimation() {
        guard let layer else { return }
        let bounce = CAKeyframeAnimation(keyPath: "transform.translation.y")
        bounce.values = [0, 14, 0, 9, 0]
        bounce.keyTimes = [0, 0.22, 0.46, 0.68, 1]
        bounce.duration = 1.05
        bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        let pulse = CAKeyframeAnimation(keyPath: "transform.scale")
        pulse.values = [1, 1.09, 1, 1.05, 1]
        pulse.keyTimes = bounce.keyTimes
        pulse.duration = bounce.duration

        let celebration = CAAnimationGroup()
        celebration.animations = [bounce, pulse]
        celebration.duration = bounce.duration
        layer.add(celebration, forKey: "focus-complete")
    }

    func beginNoteCaptureAnimation() {
        endNoteCaptureAnimation()
        noteCaptureActive = true
        setState(.noteCapture)
    }

    func endNoteCaptureAnimation() {
        noteCaptureActive = false
        captureFeedbackLayer?.removeFromSuperlayer()
        captureFeedbackLayer = nil
    }

    func playSavedAnimation() {
        endNoteCaptureAnimation()
        playCompletionAnimation()
        showFeedback("✓", color: .systemGreen, repeats: false)
        let savedFeedback = captureFeedbackLayer
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            savedFeedback?.removeFromSuperlayer()
            if self?.captureFeedbackLayer === savedFeedback {
                self?.captureFeedbackLayer = nil
            }
        }
    }

    private func showFeedback(
        _ text: String,
        color: NSColor,
        repeats: Bool
    ) {
        guard let layer else { return }
        captureFeedbackLayer?.removeFromSuperlayer()
        let feedback = CATextLayer()
        feedback.string = text
        feedback.alignmentMode = .center
        feedback.fontSize = text == "✓" ? 34 : 22
        feedback.foregroundColor = color.cgColor
        feedback.contentsScale = window?.backingScaleFactor ?? 2
        feedback.frame = CGRect(
            x: bounds.midX - 34,
            y: bounds.maxY - 42,
            width: 68,
            height: 38
        )
        feedback.shadowColor = NSColor.black.cgColor
        feedback.shadowOpacity = 0.45
        feedback.shadowRadius = 2
        layer.addSublayer(feedback)
        captureFeedbackLayer = feedback

        let pulse = CAKeyframeAnimation(keyPath: "opacity")
        pulse.values = repeats ? [0.4, 1, 0.4] : [0, 1, 1, 0]
        pulse.keyTimes = repeats ? [0, 0.5, 1] : [0, 0.15, 0.72, 1]
        pulse.duration = repeats ? 1.1 : 1.5
        pulse.repeatCount = repeats ? .infinity : 1
        feedback.add(pulse, forKey: "feedback-pulse")
    }

    private func startAnimating() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(
            withTimeInterval: SpriteSheetLayout.frameInterval,
            repeats: true
        ) {
            [weak self] _ in
            guard let self else { return }
            self.sequenceIndex =
                (self.sequenceIndex + 1) % SpriteSheetLayout.frameSequence.count
            self.needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSGraphicsContext.current?.imageInterpolation = .none
        let frame = SpriteSheetLayout.frameSequence[sequenceIndex]
        if spriteState == .noteCapture {
            drawNoteCapturePose()
            return
        }
        let cellWidth =
            sheet.size.width / CGFloat(SpriteSheetLayout.columns)
        let cellHeight =
            sheet.size.height / CGFloat(SpriteSheetLayout.rows)
        let sourceRowFromBottom =
            SpriteSheetLayout.rows - 1 - spriteState.rawValue
        let source = NSRect(
            x: CGFloat(frame) * cellWidth,
            y: CGFloat(sourceRowFromBottom) * cellHeight,
            width: cellWidth,
            height: cellHeight
        )

        let visualAnchor =
            horizontalAnchors[spriteState.rawValue][frame]
        let destination = NSRect(
            x: bounds.midX - visualAnchor * bounds.width,
            y: bounds.minY,
            width: bounds.width,
            height: bounds.height
        )
        NSGraphicsContext.saveGraphicsState()
        let bottomClip =
            bottomBleedClip[spriteState.rawValue]
        if bottomClip > 0 {
            NSBezierPath(
                rect: NSRect(
                    x: bounds.minX,
                    y: bounds.minY + bottomClip,
                    width: bounds.width,
                    height: max(0, bounds.height - bottomClip)
                )
            ).addClip()
        }
        sheet.draw(
            in: destination,
            from: source,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: false,
            hints: [.interpolation: NSImageInterpolation.none]
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawNoteCapturePose() {
        let phase = SpriteSheetLayout.frameSequence[sequenceIndex]
        let motionX: CGFloat = [-1, 0, 1, 0][phase]
        let motionY: CGFloat = [0, 1, 0, -1][phase]
        noteCaptureImage.draw(
            in: bounds.offsetBy(dx: motionX, dy: motionY),
            from: NSRect(origin: .zero, size: noteCaptureImage.size),
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: false,
            hints: [.interpolation: NSImageInterpolation.none]
        )

        // The source artwork is a single pose. Animate the notebook ink in
        // sync with a small hand/body movement so capture visibly reads as the
        // companion writing, rather than as a frozen sprite with a status icon.
        let scale = bounds.width / 176
        let ink = NSBezierPath()
        let strokeCount = min(3, phase + 1)
        for index in 0..<strokeCount {
            let y = (87 - CGFloat(index) * 3.2) * scale + motionY
            let startX = (67 + CGFloat(index) * 1.5) * scale + motionX
            let length = (phase == index ? 10 : 15) * scale
            ink.move(to: NSPoint(x: startX, y: y))
            ink.curve(
                to: NSPoint(x: startX + length, y: y + 0.5 * scale),
                controlPoint1: NSPoint(x: startX + length * 0.35, y: y + scale),
                controlPoint2: NSPoint(x: startX + length * 0.7, y: y - scale)
            )
        }
        NSColor(calibratedRed: 0.24, green: 0.12, blue: 0.06, alpha: 0.95)
            .setStroke()
        ink.lineWidth = max(1, 1.25 * scale)
        ink.lineCapStyle = .round
        ink.stroke()
    }
}
