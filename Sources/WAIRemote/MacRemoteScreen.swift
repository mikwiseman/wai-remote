import AppKit
import SwiftUI
import WebRTC
import RemoteCore
import AVFoundation

struct MacRemoteScreen: NSViewRepresentable {
    @ObservedObject var model: MacViewerModel
    func makeNSView(context: Context) -> RemoteScreenView { RemoteScreenView(model: model) }
    func updateNSView(_ view: RemoteScreenView, context: Context) { view.update() }
    static func dismantleNSView(_ view: RemoteScreenView, coordinator: ()) { view.detach() }
}

final class FrameRenderer: NSObject, RTCVideoRenderer {
    private let display: AVSampleBufferVideoRenderer
    var onFrame: (() -> Void)?
    private let lock = NSLock()
    private var delivered = false
    private var previousFrameTime = 0.0
    private var reportTime = 0.0
    private var frameGaps: [Double] = []
    private let timing = FrameTimingLog("render")
    private let enqueuing = FrameTimingLog("display-enqueue")
    private var active = true
    init(display: AVSampleBufferDisplayLayer) { self.display = display.sampleBufferRenderer }
    func awaitNextFrame() {
        lock.lock(); delivered = false; lock.unlock()
    }
    func stop() {
        lock.lock()
        active = false
        display.flush(removingDisplayedImage: true)
        lock.unlock()
    }
    func setSize(_ size: CGSize) {} // RemoteViewport owns the aspect-fit geometry.
    func renderFrame(_ frame: RTCVideoFrame?) {
        guard let frame else { return }
        timing.frame(frame.timeStampNs)
        lock.lock()
        defer { lock.unlock() }
        guard active else { return }
        if display.status == .failed { display.flush() }
        // Never create an application-side video queue or block the UI waiting
        // for a drawable. The next decoded frame supersedes a congested frame.
        guard display.isReadyForMoreMediaData, let sample = VideoSampleBuffer.make(frame) else {
            PerformanceLog.record("display-skipped")
            return
        }
        display.enqueue(sample)
        enqueuing.frame(frame.timeStampNs)
        let first = !delivered; delivered = true
        if PerformanceLog.enabled {
            let now = ProcessInfo.processInfo.systemUptime
            if previousFrameTime > 0 { frameGaps.append((now - previousFrameTime) * 1000) }
            previousFrameTime = now
            if reportTime == 0 { reportTime = now }
            if now - reportTime >= 1, !frameGaps.isEmpty {
                let gaps = frameGaps.sorted()
                PerformanceLog.record("renderer", ["fps": Double(gaps.count) / (now - reportTime),
                    "gapP95Ms": gaps[Int(ceil(Double(gaps.count) * 0.95)) - 1],
                    "gapMaxMs": gaps.last!, "gapsOver100Ms": gaps.filter { $0 > 100 }.count])
                display.loadVideoPerformanceMetrics { metrics in
                    guard let metrics else { return }
                    PerformanceLog.record("display-metrics", ["frames": metrics.totalNumberOfFrames,
                        "dropped": metrics.numberOfDroppedFrames, "corrupted": metrics.numberOfCorruptedFrames,
                        "delaySeconds": metrics.totalAccumulatedFrameDelay])
                }
                frameGaps.removeAll(keepingCapacity: true); reportTime = now
            }
        }
        if first { DispatchQueue.main.async { [weak self] in self?.onFrame?() } }
    }
}

final class RemoteScreenView: NSView, NSTextInputClient {
    private let model: MacViewerModel
    private var video: DecodedVideoView?
    private let ink = InkView()
    private(set) var renderer: FrameRenderer?
    private var track: RTCVideoTrack?
    private var pressedButtons = Set<Int>()
    private var zoom: CGFloat = 1
    private var panOffset = CGPoint.zero
    private var zoomRevision = 0
    private var marked = NSAttributedString(string: "")
    private static let edgeSnapMargin: CGFloat = 12
    private static let innerEdgeSnap: Double = 0.003
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { bounds.contains(convert(point, from: superview)) ? self : nil }

    init(model: MacViewerModel) {
        self.model = model
        self.zoomRevision = model.resetZoomRevision
        super.init(frame: .zero)
        wantsLayer = true; layer?.backgroundColor = NSColor.black.cgColor
        addSubview(ink)
        setAccessibilityElement(true); setAccessibilityRole(.image)
        setAccessibilityLabel("Экран другого Mac. Нажмите для управления. Command Option Escape освобождает клавиатуру.")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    private var baseViewport: RemoteViewport {
        RemoteViewport(width: bounds.width, height: bounds.height,
                       sourceWidth: Double(model.session.state?.surface.width ?? 1920),
                       sourceHeight: Double(model.session.state?.surface.height ?? 1080))
    }
    private func clampedPan(_ proposed: CGPoint, for zoom: CGFloat) -> CGPoint {
        guard zoom > 1.001 else { return .zero }
        let fit = baseViewport
        let scaledW = fit.width * zoom, scaledH = fit.height * zoom
        let limitX = max(0, (scaledW - bounds.width) / 2)
        let limitY = max(0, (scaledH - bounds.height) / 2)
        return CGPoint(x: max(-limitX, min(limitX, proposed.x)),
                       y: max(-limitY, min(limitY, proposed.y)))
    }
    private var videoFrame: NSRect {
        let fit = baseViewport
        guard zoom > 1.001 else { return NSRect(x: fit.x, y: fit.y, width: fit.width, height: fit.height) }
        let w = fit.width * zoom, h = fit.height * zoom
        let clamped = clampedPan(panOffset, for: zoom)
        return NSRect(x: (bounds.width - w) / 2 + clamped.x, y: (bounds.height - h) / 2 + clamped.y, width: w, height: h)
    }
    override func layout() {
        super.layout()
        panOffset = clampedPan(panOffset, for: zoom)
        let frame = videoFrame
        if let video, video.frame != frame { video.frame = frame }
        if ink.frame != frame { ink.frame = frame }
    }
    func update() {
        if track !== model.track {
            detach()
            if let track = model.track {
                // Each track gets a fresh layer, so a disconnected Mac cannot
                // leave its last frame behind the next connection's status.
                let video = DecodedVideoView(frame: .zero)
                self.video = video; self.track = track
                addSubview(video, positioned: .below, relativeTo: ink)
                let renderer = FrameRenderer(display: video.display)
                renderer.onFrame = { [weak self, weak model, weak track] in
                    guard let self, let model, let track,
                          self.track === track, model.track === track else { return }
                    model.receivedFrame = true
                }
                self.renderer = renderer; track.add(renderer)
            }
        }
        // A brief ICE interruption can resume on the same track. Its next
        // displayed frame must dismiss the waiting overlay again.
        if !model.receivedFrame { renderer?.awaitNextFrame() }
        if zoomRevision != model.resetZoomRevision {
            zoomRevision = model.resetZoomRevision
            zoom = 1; panOffset = .zero
            needsLayout = true
        }
        ink.referenceWidth = Double(model.session.state?.surface.width ?? 1920)
        let strokes = model.visibleStrokes
        if ink.strokes != strokes { ink.strokes = strokes }
        let frame = videoFrame
        if ink.frame != frame || (video != nil && video?.frame != frame) { needsLayout = true }
    }
    func detach() {
        renderer?.onFrame = nil
        if let renderer { track?.remove(renderer) }
        renderer?.stop()
        renderer = nil; track = nil
        video?.removeFromSuperview(); video = nil
        pressedButtons.removeAll(); zoom = 1; panOffset = .zero
    }
    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect], owner: self))
        super.updateTrackingAreas()
    }
    private func snapEdge(_ value: Double) -> Double {
        if value <= Self.innerEdgeSnap { return 0 }
        if value >= 1 - Self.innerEdgeSnap { return 1 }
        return value
    }
    private func point(_ event: NSEvent, clamp: Bool = false, snapNearEdge: Bool = false) -> InkPoint? {
        let local = convert(event.locationInWindow, from: nil), frame = videoFrame
        guard frame.width > 0, frame.height > 0 else { return nil }
        let nx = Double((local.x - frame.minX) / frame.width)
        let ny = Double((local.y - frame.minY) / frame.height)
        if (0...1).contains(nx) && (0...1).contains(ny) {
            return snapNearEdge ? InkPoint(snapEdge(nx), snapEdge(ny)) : InkPoint(nx, ny)
        }
        if clamp || (snapNearEdge && frame.insetBy(dx: -Self.edgeSnapMargin, dy: -Self.edgeSnapMargin).contains(local)) {
            return InkPoint(snapEdge(min(1, max(0, nx))), snapEdge(min(1, max(0, ny))))
        }
        return nil
    }
    private func followZoomedPointer(_ event: NSEvent) {
        guard zoom > 1.001, bounds.width > 0, bounds.height > 0 else { return }
        let local = convert(event.locationInWindow, from: nil)
        let fit = baseViewport
        let limitX = max(0, (fit.width * zoom - bounds.width) / 2)
        let limitY = max(0, (fit.height * zoom - bounds.height) / 2)
        let fx = max(0, min(1, local.x / bounds.width))
        let fy = max(0, min(1, local.y / bounds.height))
        // Smooth edge-reachable pan: center stays calm, moving toward edges reveals the zoomed corner.
        let target = CGPoint(x: (0.5 - fx) * 2 * limitX, y: (0.5 - fy) * 2 * limitY)
        panOffset = CGPoint(x: panOffset.x + (target.x - panOffset.x) * 0.22,
                            y: panOffset.y + (target.y - panOffset.y) * 0.22)
        needsLayout = true
    }
    private func pointer(_ action: String, _ event: NSEvent, button: Int = 0) {
        if action == "move" && pressedButtons.isEmpty { followZoomedPointer(event) }
        guard let point = point(event, clamp: !pressedButtons.isEmpty, snapNearEdge: action == "move" && !model.canDraw) else { return }
        if action == "down" { window?.makeFirstResponder(self); pressedButtons.insert(button) }
        if model.canDraw, button == 0 {
            if model.tool == .eraser {
                switch action {
                case "down": erase(at: point)
                case "move" where pressedButtons.contains(0): erase(at: point)
                case "up": model.finishErase()
                default: break
                }
            } else {
                switch action {
                case "down": model.beginStroke(at: point)
                case "move" where pressedButtons.contains(0): model.appendStroke(at: point)
                case "up": model.endStroke()
                default: break
                }
            }
        } else {
            model.pointer(action, at: point, button: button, modifiers: modifiers(event), clickCount: action == "down" ? event.clickCount : nil)
        }
        if action == "up" { pressedButtons.remove(button) }
    }
    override func mouseExited(with event: NSEvent) {
        // Reaching past the viewport edge delivers one final clamped edge move
        // so fast sweeps still trigger the remote Mac's auto-hidden Dock or Menu Bar.
        guard model.canControl, pressedButtons.isEmpty,
              let edge = point(event, clamp: true, snapNearEdge: true),
              edge.x == 0 || edge.x == 1 || edge.y == 0 || edge.y == 1 else { return }
        model.pointer("move", at: edge, button: 0, modifiers: modifiers(event))
    }
    private func erase(at point: InkPoint) {
        let frame = videoFrame
        guard frame.width > 0, frame.height > 0 else { return }
        let p = CGPoint(x: point.x * frame.width, y: point.y * frame.height)
        for stroke in model.strokes.reversed() where stroke.author == model.identity?.id && stroke.complete && !model.hiddenIDs.contains(stroke.id) {
            let pts = stroke.points.map { CGPoint(x: $0.x * frame.width, y: $0.y * frame.height) }
            let width = stroke.width * frame.width / max(1, ink.referenceWidth) * (stroke.tool == .marker ? 3 : 1)
            let radius = 12 + width / 2
            guard !pts.isEmpty else { continue }
            if pts.count == 1 {
                if hypot(p.x - pts[0].x, p.y - pts[0].y) <= radius { model.markErased(stroke.id); return }
                continue
            }
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                let dx = b.x - a.x, dy = b.y - a.y, len2 = dx * dx + dy * dy
                let t = len2 == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
                if hypot(p.x - (a.x + dx * t), p.y - (a.y + dy * t)) <= radius {
                    model.markErased(stroke.id)
                    return
                }
            }
        }
    }
    override func mouseDown(with event: NSEvent) { pointer("down", event) }
    override func mouseUp(with event: NSEvent) { pointer("up", event) }
    override func mouseDragged(with event: NSEvent) { pointer("move", event) }
    override func mouseMoved(with event: NSEvent) { pointer("move", event) }
    override func rightMouseDown(with event: NSEvent) { pointer("down", event, button: 2) }
    override func rightMouseUp(with event: NSEvent) { pointer("up", event, button: 2) }
    override func rightMouseDragged(with event: NSEvent) { pointer("move", event, button: 2) }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { pointer("down", event, button: 1) }
        else if event.buttonNumber == 3 { model.key("BracketLeft", modifiers: ["Meta"]) }
        else if event.buttonNumber == 4 { model.key("BracketRight", modifiers: ["Meta"]) }
    }
    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { pointer("up", event, button: 1) }
    }
    override func otherMouseDragged(with event: NSEvent) {
        if event.buttonNumber == 2 { pointer("move", event, button: 1) }
    }
    override func magnify(with event: NSEvent) {
        applyMagnification(event.magnification, at: convert(event.locationInWindow, from: nil))
    }
    func applyMagnification(_ delta: CGFloat, at local: NSPoint) {
        guard model.connected, model.receivedFrame else { return }
        let frame = videoFrame
        let anchor: InkPoint = (frame.width > 0 && frame.height > 0)
            ? InkPoint(min(1, max(0, (local.x - frame.minX) / frame.width)),
                       min(1, max(0, (local.y - frame.minY) / frame.height)))
            : InkPoint(0.5, 0.5)
        let nextZoom = max(1, min(4, zoom * (1 + delta)))
        let snappedZoom: CGFloat = nextZoom < 1.03 ? 1 : nextZoom
        zoom = snappedZoom
        if snappedZoom == 1 {
            panOffset = .zero
        } else {
            let fit = baseViewport
            let w = fit.width * snappedZoom, h = fit.height * snappedZoom
            let desired = CGPoint(x: local.x - bounds.midX - (CGFloat(anchor.x) - 0.5) * w,
                                  y: local.y - bounds.midY - (CGFloat(anchor.y) - 0.5) * h)
            panOffset = clampedPan(desired, for: snappedZoom)
        }
        needsLayout = true
        if abs(model.viewportZoom - zoom) > 0.01 { model.viewportZoom = zoom }
    }
    static func scrollPhaseString(_ phase: NSEvent.Phase) -> String? {
        if phase.contains(.began) { return "began" }
        if phase.contains(.changed) || phase.contains(.stationary) { return "changed" }
        if phase.contains(.ended) { return "ended" }
        if phase.contains(.cancelled) { return "cancelled" }
        return nil
    }
    static func momentumPhaseString(_ phase: NSEvent.Phase) -> String? {
        if phase.contains(.began) { return "began" }
        if phase.contains(.changed) || phase.contains(.stationary) { return "changed" }
        if phase.contains(.ended) || phase.contains(.cancelled) { return "ended" }
        return nil
    }
    override func scrollWheel(with event: NSEvent) {
        guard let point = point(event, clamp: true) else { return }
        if event.phase == .mayBegin && event.momentumPhase.isEmpty { return }
        let momentum = Self.momentumPhaseString(event.momentumPhase)
        let touchPhase = momentum == nil ? Self.scrollPhaseString(event.phase) : nil
        // Trackpad deltas are exact pixels; discrete mouse wheels report lines.
        let scale = event.hasPreciseScrollingDeltas ? 1.0 : 12.0
        let dx = -Double(event.scrollingDeltaX) * scale
        let dy = -Double(event.scrollingDeltaY) * scale
        guard dx != 0 || dy != 0 || touchPhase != nil || momentum != nil else { return }
        model.pointer("scroll", at: point, dx: dx, dy: dy, modifiers: modifiers(event),
                      scrollPhase: touchPhase, momentumPhase: momentum)
    }
    private func modifiers(_ event: NSEvent) -> [String] {
        [(.command, "Meta"), (.control, "Control"), (.option, "Alt"), (.shift, "Shift")]
            .compactMap { (flag: NSEvent.ModifierFlags, name: String) in event.modifierFlags.contains(flag) ? name : nil }
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return false }
        if model.canDraw, event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, event.keyCode == 6 {
            model.editInk("undo"); return true
        }
        guard model.canControl, event.modifierFlags.contains(.command) else { return false }
        // Exact modifier sets: every other combination belongs to the remote Mac.
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        // Always leave an escape hatch and the app's own Quit shortcut on this Mac.
        if (flags == [.command, .option] && event.keyCode == 53) || (flags == .command && event.keyCode == 12) {
            model.releaseInput(); window?.makeFirstResponder(nil)
            return event.keyCode != 12
        }
        if (flags == .command && [4, 46, 43, 29].contains(event.keyCode)) ||
            (flags == [.command, .option] && event.keyCode == 4) {
            model.liftHeldInput()
            return false
        }
        if flags == .command && event.keyCode == 9 {
            paste(nil); return true
        }
        guard let code = InputInjector.keyCodes.first(where: { $0.value == event.keyCode })?.key else { return false }
        // AppKit can consume key-up after a handled command equivalent. Send
        // the whole shortcut now, so a later click cannot inherit a held key.
        model.key(code, modifiers: modifiers(event)); return true
    }
    @objc func paste(_ sender: Any?) {
        model.paste()
    }
    @objc func copy(_ sender: Any?) { model.key("KeyC", modifiers: ["Meta"]) }
    @objc func cut(_ sender: Any?) { model.key("KeyX", modifiers: ["Meta"]) }
    override func selectAll(_ sender: Any?) { model.key("KeyA", modifiers: ["Meta"]) }
    override func keyDown(with event: NSEvent) {
        if model.canDraw {
            if event.keyCode == 53 { model.changeMode(.control) }
            return
        }
        guard model.canControl else { return }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        // Non-conflicting shortcuts for remote macOS system actions local macOS normally intercepts.
        if flags == [.control, .option] {
            switch event.keyCode {
            case 49: model.systemAction("spotlight"); return
            case 2: model.systemAction("dock"); return
            case 126: model.systemAction("missionControl"); return
            case 123: model.systemAction("spaceLeft"); return
            case 124: model.systemAction("spaceRight"); return
            default: break
            }
        }
        if event.modifierFlags.intersection([.command, .control]).isEmpty,
           ![36,48,51,53,76,96,97,98,99,100,101,103,109,111,115,116,117,118,119,120,121,122,123,124,125,126].contains(event.keyCode) {
            interpretKeyEvents([event])
        } else if let code = InputInjector.keyCodes.first(where: { $0.value == event.keyCode })?.key {
            model.keyEvent(code, action: "down", modifiers: modifiers(event))
        }
    }
    override func keyUp(with event: NSEvent) {
        guard let code = InputInjector.keyCodes.first(where: { $0.value == event.keyCode })?.key else { return }
        model.keyEvent(code, action: "up", modifiers: modifiers(event))
    }
    override func flagsChanged(with event: NSEvent) {
        let flag: NSEvent.ModifierFlags
        switch event.keyCode {
        case 54, 55: flag = .command
        case 56, 60: flag = .shift
        case 58, 61: flag = .option
        case 59, 62: flag = .control
        default: return
        }
        guard let code = InputInjector.keyCodes.first(where: { $0.value == event.keyCode })?.key else { return }
        // Aggregate flags can remain set while the other side is still held.
        let down = event.modifierFlags.contains(flag) && !model.heldKeys.contains(code)
        model.keyEvent(code, action: down ? "down" : "up", modifiers: modifiers(event))
    }
    override func resignFirstResponder() -> Bool {
        model.liftHeldInput(); pressedButtons.removeAll(); unmarkText()
        return super.resignFirstResponder()
    }
    // interpretKeyEvents uses the NSResponder entry point for simple text;
    // input methods use NSTextInputClient's replacement-range entry point.
    override func insertText(_ insertString: Any) {
        insertText(insertString, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String ?? "")
        unmarkText(); model.text(text)
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = (string as? NSAttributedString) ?? NSAttributedString(string: string as? String ?? "")
    }
    func unmarkText() { marked = NSAttributedString(string: "") }
    func selectedRange() -> NSRange { NSRange(location: marked.length, length: 0) }
    func markedRange() -> NSRange { NSRange(location: marked.length == 0 ? NSNotFound : 0, length: marked.length) }
    func hasMarkedText() -> Bool { marked.length > 0 }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        window?.convertToScreen(convert(NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 20), to: nil)) ?? .zero
    }
    func characterIndex(for point: NSPoint) -> Int { 0 }
    override func doCommand(by selector: Selector) {
        let commands = ["insertNewline:":"Enter", "insertTab:":"Tab", "deleteBackward:":"Backspace", "cancelOperation:":"Escape"]
        if let key = commands[NSStringFromSelector(selector)] { model.key(key) }
    }
}

struct ViewerWindowView: View {
    @ObservedObject var model: MacViewerModel
    @State private var inlineInvite = ""
    @State private var showingInviteField = false
    @FocusState private var inlineInviteFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.black
            MacRemoteScreen(model: model)
        }
        .overlay {
            if !model.connected || !model.receivedFrame {
                connectingOverlay
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if model.connected && model.receivedFrame && model.mode == .draw {
                FloatingOverlay {
                    ViewerDrawingDock(model: model)
                }
                .fixedSize()
                .padding(.bottom, 18)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.14) : Bauspiel.Motion.move, value: model.mode)
        .animation(reduceMotion ? .easeInOut(duration: 0.14) : Bauspiel.Motion.quick, value: model.receivedFrame)
        .frame(minWidth: 640, minHeight: 420)
        .alert("Не удалось вставить", isPresented: Binding(get: { model.pasteFailure != nil }, set: { if !$0 { model.pasteFailure = nil } })) {
            Button("OK") { model.pasteFailure = nil }
        } message: { Text(model.pasteFailure ?? "") }
    }

    private var connectingOverlay: some View {
        let active = (model.connecting || model.connected) && !model.connectionBusy
        return ZStack {
            RemoteBackdrop(forceDark: true)
            VStack(spacing: 0) {
                RemoteBrandMark(size: 64)
                    .padding(.bottom, 28)

                Text(model.computerName)
                    .bauspiel(Bauspiel.Typography.display)
                    .foregroundStyle(Bauspiel.Palette.ink)

                HStack(spacing: 10) {
                    if active {
                        WorkingDots(dotSize: 6)
                    } else if model.connectionBusy || model.needsNewInvitation {
                        NeedsSign(size: 18)
                    } else {
                        LiveSign(color: Bauspiel.Palette.grey, size: 8)
                    }
                    LabelText(model.status, role: Bauspiel.Typography.heading)
                        .foregroundStyle(Bauspiel.Palette.ink)
                }
                .padding(.top, 12)

                if !model.detail.isEmpty {
                    Text(model.detail)
                        .bauspiel(Bauspiel.Typography.note)
                        .foregroundStyle(Bauspiel.Palette.grey)
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)
                }

                if model.connectionBusy {
                    HStack(spacing: 14) {
                        Button { model.disconnect() } label: {
                            LabelText("Отменить")
                        }
                        .remoteQuietButton()
                        Button {
                            if model.canSwitchConnection { model.switchConnection() }
                            else { model.retryConnection() }
                        } label: {
                            LabelText(model.canSwitchConnection ? "Подключиться здесь" : "Повторить")
                        }
                        .remotePrimaryButton()
                    }
                    .padding(.top, 24)
                } else if model.needsNewInvitation {
                    VStack(spacing: 12) {
                        if showingInviteField {
                            HStack(spacing: 8) {
                                FieldBlock(focused: inlineInviteFocused) {
                                    TextField("Вставьте новую ссылку приглашения", text: $inlineInvite)
                                        .textFieldStyle(.plain)
                                        .bauspiel(Bauspiel.Typography.body)
                                        .focused($inlineInviteFocused)
                                        .onSubmit(submitInlineInvite)
                                }
                                Button(action: submitInlineInvite) {
                                    LabelText("Подключиться")
                                }
                                .remotePrimaryButton()
                                .disabled(inlineInvite.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            .frame(maxWidth: 400)
                        }
                        HStack(spacing: 14) {
                            Button { model.connect() } label: {
                                LabelText("Повторить")
                            }
                            .remoteQuietButton()
                            Button(action: pasteFreshInvitation) {
                                LabelText("Вставить приглашение")
                            }
                            .remotePrimaryButton()
                        }
                    }
                    .padding(.top, 24)
                } else if !active {
                    Button { model.connect() } label: {
                        LabelText("Подключиться снова")
                    }
                    .remotePrimaryButton()
                    .padding(.top, 24)
                }
            }
            .frame(maxWidth: 440)
            .padding(32)
        }
        .preferredColorScheme(.dark)
        .onChange(of: model.needsNewInvitation) { _, needed in
            if !needed {
                showingInviteField = false
                inlineInvite = ""
            }
        }
    }

    private func submitInlineInvite() {
        let trimmed = inlineInvite.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        showingInviteField = false
        inlineInvite = ""
        model.connect(to: trimmed)
    }

    private func pasteFreshInvitation() {
        if let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let parsed = try? RemoteInvite(raw), parsed.secret != nil {
            showingInviteField = false
            inlineInvite = ""
            model.connect(to: raw)
            return
        }
        showingInviteField = true
        inlineInviteFocused = true
    }
}

/// Hosts a SwiftUI control in its own AppKit subview so it reliably renders and
/// receives clicks above `RemoteScreenView`'s hardware `AVSampleBufferDisplayLayer`.
private struct FloatingOverlay<Content: View>: NSViewRepresentable {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    func makeNSView(context: Context) -> NSHostingView<Content> {
        let view = NSHostingView(rootView: content)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        return view
    }
    func updateNSView(_ view: NSHostingView<Content>, context: Context) {
        view.rootView = content
    }
}

/// Optional Liquid Glass drawing capsule with Bauhaus tool blocks — appears only when annotating.
private struct ViewerDrawingDock: View {
    @ObservedObject var model: MacViewerModel
    @Namespace private var toolSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let tools: [DrawingTool] = [.pen, .marker, .arrow, .eraser]
    private static let inks = Array(zip(InkStore.colors, ["Коралловый", "Синий", "Жёлтый", "Зелёный"]))
    private static let widths: [(Double, String)] = [(2, "Тонкая"), (4, "Средняя"), (8, "Толстая")]

    var body: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(Self.tools) { tool in
                        let selected = model.tool == tool
                        Button {
                            withAnimation(reduceMotion ? .none : Bauspiel.Motion.slide) {
                                model.tool = tool
                            }
                        } label: {
                            Image(systemName: tool.symbol)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(selected ? Bauspiel.Palette.onInk : Bauspiel.Palette.ink)
                                .frame(width: 30, height: 30)
                                .background {
                                    if selected {
                                        RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous)
                                            .fill(Bauspiel.Palette.ink)
                                            .matchedGeometryEffect(id: "drawTool", in: toolSelection)
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(tool.title)
                        .accessibilityLabel(tool.title)
                    }
                }

                Menu {
                    Picker("Цвет", selection: $model.color) {
                        ForEach(Self.inks, id: \.0) { ink in
                            Text(ink.1).tag(ink.0)
                        }
                    }
                    Divider()
                    Picker("Толщина", selection: $model.width) {
                        ForEach(Self.widths, id: \.0) { width in
                            Text(width.1).tag(width.0)
                        }
                    }
                } label: {
                    Circle()
                        .fill(Bauspiel.Palette.color(hex: model.color))
                        .overlay(Circle().stroke(Bauspiel.Palette.ink.opacity(0.9), lineWidth: 1.5))
                        .frame(width: 11 + model.width * 1.1, height: 11 + model.width * 1.1)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 30, height: 30)
                .help("Цвет и толщина")
                .accessibilityLabel("Цвет и толщина")

                Rectangle().fill(Bauspiel.Palette.edge.opacity(0.4)).frame(width: 1, height: 16)

                dockAction(symbol: "arrow.uturn.backward", label: "Отменить") { model.editInk("undo") }
                dockAction(symbol: "trash", label: "Очистить рисунки") { model.editInk("clear") }

                Button {
                    model.changeMode(.control)
                } label: {
                    LabelText("Готово")
                }
                .remotePrimaryButton()
                .padding(.leading, 2)
            }
            .padding(.horizontal, 10)
            .frame(height: Bauspiel.Size.capsuleHeight)
            .glassBlock(.capsule, interactive: true, darkOverVideo: true)
        }
        .preferredColorScheme(.dark)
    }

    private func dockAction(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Bauspiel.Palette.ink)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
