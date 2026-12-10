import AppKit
import SwiftUI
import ScreenCaptureKit
import CryptoKit
import RemoteCore
import WebRTC

struct Offer: Codable {
    let hostID: String
    let peerID: String
    let publicKey: String
    let nonce: String
    let expiresAt: Double
    let name: String
    let sdp: String
    var localPointer: Bool? = nil
    var lateInput: Bool? = nil
    var replaceSessionID: String? = nil
}
struct PendingPeer: Identifiable {
    var id: String { offer.peerID }
    let offer: Offer
}
struct SharedWindowChoice: Identifiable {
    let window: SCWindow
    var id: CGWindowID { window.windowID }
    var name: String { [window.owningApplication?.applicationName, window.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
}

final class HostModel: ObservableObject {
    @Published var status = "Доступ закрыт"
    @Published var detail = "Откройте доступ, когда будете готовы."
    @Published var sharing = false
    @Published var starting = false
    @Published private(set) var reconnecting = false
    @Published private(set) var registered = false
    @Published private(set) var accessEnabled: Bool
    @Published var backgroundNotice: String?
    @Published private(set) var suspended = false
    private var accessActivity: NSObjectProtocol?
    private var sleeping = false
    private var resumeAfter: TimeInterval = 0
    @Published var isLab = false
    @Published var connectedName: String?
    @Published var pending: PendingPeer?
    @Published var invite = ""
    @Published var localDrawing = false
    @Published var screenAllowed = CGPreflightScreenCaptureAccess()
    @Published var controlAllowed = CGPreflightPostEventAccess()
    @Published var gateway = UserDefaults.standard.string(forKey: "signalingGateway") ?? "https://waiwai.is/remote/connect/"
    @Published private(set) var peers: [TrustedPeer]
    @Published private(set) var sharedWindowName: String?
    @Published private(set) var independentPointer = false
    @Published var independentPointerPreferred: Bool {
        didSet {
            defaults.set(independentPointerPreferred, forKey: "independentPointerPreferred")
            if oldValue != independentPointerPreferred {
                applyPointerPreferenceLive()
            }
        }
    }
    let identity: DeviceIdentity
    private let defaults: UserDefaults
    private let peersURL: URL
    private let disableBackgroundAccess: () -> Void
    private var factory: RTCPeerConnectionFactory
    private var capture: VideoCapture?
    private var captureStartTask: Task<Void, Never>?
    private var capturedDisplay: SCDisplay?
    private var capturedWindow: SCWindow?
    private var resizingWindow = false
    private var signaling: Signaling?
    private let signalSender: (([String: Any]) -> Void)?
    private var transport: PeerTransport?
    private var iceConfiguration = ICEConfiguration.local
    private(set) var machine: SessionMachine?
    private var activePeer: TrustedPeer?
    private var sessionStartedAt: TimeInterval?
    private let injector = InputInjector()
    private var remotePointer: RemotePointer?
    private var viewerHasLocalPointer = false
    private var overlay: InkOverlay?
    private var labWindow: NSWindow?
    private var inputTestWindow: NSWindow?
    private var labImage: NSImageView?
    private var labInk: InkView?
    private var secret: Data?
    private var seenNonces: [String: Date] = [:]
    private var tick: Timer?
    private var rejectedInput: [String: Int] = [:]
    private var observers: [NSObjectProtocol] = []
    private var localStrokeID: String?
    private var activity: NSObjectProtocol?
    private var connectionDeadline: TimeInterval?
    private var connectionGeneration = UUID()
    private var capturedScreenFrame: CGRect?
    @Published var permissionRequested = false
    private var surface = Surface(id: "lab", width: 1280, height: 800)

    init(identity: DeviceIdentity, defaults: UserDefaults = .standard, peersURL: URL = KeyStore.peersURL,
         disableBackgroundAccess: @escaping () -> Void = BackgroundAccess.disable,
         signalSender: (([String: Any]) -> Void)? = nil) {
        self.identity = identity
        self.signalSender = signalSender
        self.defaults = defaults
        self.independentPointerPreferred = defaults.object(forKey: "independentPointerPreferred") as? Bool ?? false
        self.peersURL = peersURL
        self.peers = KeyStore.peers(at: peersURL)
        self.disableBackgroundAccess = disableBackgroundAccess
        self.accessEnabled = PersistentAccess.read(from: defaults) != nil
        RTCInitializeSSL()
        factory = RTCPeerConnectionFactory(encoderFactory: ScreenVideoEncoderFactory(), decoderFactory: ScreenVideoDecoderFactory())
        for event in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willSleepNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                if event == NSWorkspace.willSleepNotification { self?.sleeping = true }
                self?.suspendAccess(reason: "Доступ возобновится после разблокировки Mac")
            })
        }
        for event in [NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didWakeNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                self?.sleeping = false
                self?.restoreAccess()
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.sharing, !self.isLab, self.capturedWindow == nil else { return }
            // AppKit posts this for unrelated display/settings changes too.
            let screen = NSScreen.screens.first { String(($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32) ?? 0) == self.surface.id }
            guard let screen, screen.frame == self.capturedScreenFrame else {
                self.stop(reason: "Обновляем общий экран…", cause: "display-changed", preservingAccess: true); return
            }
            if let machine = self.machine { self.apply(machine.setDisplays(self.availableDisplays())) }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshPermissions()
        })
        // Extra defense on current macOS, not a documented security API. Physical lock verification remains a release gate.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenLocked), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(screenUnlocked), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        tick = Timer.connectionTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.housekeeping() }
    }
    deinit {
        tick?.invalidate()
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        DistributedNotificationCenter.default().removeObserver(self)
        if let accessActivity { ProcessInfo.processInfo.endActivity(accessActivity) }
    }
    @objc private func screenLocked() { DispatchQueue.main.async { [weak self] in self?.suspendAccess(reason: "Mac заблокирован. Ждём разблокировки.") } }
    @objc private func screenUnlocked() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if SharingRelaunch.sessionActive { self.sleeping = false }
            self.restoreAccess()
        }
    }
    private func suspendAccess(reason: String) {
        guard sharing || starting || accessEnabled else { return }
        stop(reason: reason, cause: "session-suspended", preservingAccess: true)
        suspended = accessEnabled
    }
    private func keepAvailable() {
        guard accessEnabled, accessActivity == nil else { return }
        accessActivity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled, .automaticTerminationDisabled], reason: "WAI Remote: доступ открыт")
    }
    func restoreAccess() {
        guard accessEnabled, !sharing, !starting, !sleeping,
              ProcessInfo.processInfo.systemUptime >= resumeAfter,
              let saved = PersistentAccess.read(from: defaults) else { return }
        keepAvailable()
        guard SharingRelaunch.sessionActive else { suspended = true; status = "Mac заблокирован. Ждём разблокировки."; return }
        suspended = false
        resumeAfter = ProcessInfo.processInfo.systemUptime + 5
        switch saved.target {
        case .display, .independentDisplay: start(lab: false)
        case .window(let pid, let id, let launchedAt, let boot):
            guard SharingRelaunch.currentBootSession == boot,
                  NSRunningApplication(processIdentifier: pid)?.launchDate == launchedAt else {
                stop(reason: "Общее окно закрыто. Выберите другое окно.", cause: "window-closed"); return
            }
            let generation = connectionGeneration
            starting = true
            Task { @MainActor in
                let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard generation == connectionGeneration else { return }
                starting = false
                guard accessEnabled, SharingRelaunch.sessionActive else { return }
                guard let window = content?.windows.first(where: { $0.windowID == id && $0.owningApplication?.processID == pid }) else {
                    stop(reason: "Общее окно закрыто. Выберите другое окно.", cause: "window-closed"); return
                }
                start(lab: false, window: window)
            }
        }
    }
    private func rememberAccess() {
        guard !isLab else { return }
        let target: PersistentAccess.Target
        if let window = capturedWindow, let pid = window.owningApplication?.processID,
           let launchedAt = NSRunningApplication(processIdentifier: pid)?.launchDate,
           let boot = SharingRelaunch.currentBootSession {
            target = .window(pid: pid, id: window.windowID, launchedAt: launchedAt, boot: boot)
        } else if capturedWindow == nil { target = independentPointer ? .independentDisplay : .display }
        else { return }
        PersistentAccess.save(.init(target: target), to: defaults)
        accessEnabled = true; suspended = false
        keepAvailable()
        backgroundNotice = BackgroundAccess.enable()
    }
    func refreshPermissions() {
        let screen = CGPreflightScreenCaptureAccess(), control = CGPreflightPostEventAccess()
        if screenAllowed != screen { screenAllowed = screen }
        if controlAllowed != control { controlAllowed = control }
        if sharing, let machine { apply(machine.setSystemControlAllowed(isLab || control)) }
    }
    func showInputTest() {
        if inputTestWindow == nil {
            let window = NSWindow(contentRect: NSRect(x:0,y:0,width:760,height:620), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
            window.contentMinSize = NSSize(width: 680, height: 580)
            window.title = "Проверка ввода — WAI Remote"; window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .aqua)
            window.contentViewController = NSHostingController(rootView: InputTestView())
            inputTestWindow = window
        }
        inputTestWindow?.center(); inputTestWindow?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    }
    func requestScreen() {
        permissionRequested = true
        _ = CGRequestScreenCaptureAccess(); refreshPermissions()
        if !screenAllowed { openPermissionSettings("Privacy_ScreenCapture") }
    }
    func requestControl() {
        permissionRequested = true
        _ = CGRequestPostEventAccess(); refreshPermissions()
        if !controlAllowed { openPermissionSettings("Privacy_Accessibility") }
    }
    private func openPermissionSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) { NSWorkspace.shared.open(url) }
    }
    func prepareForUpdateRelaunch() {
        var target: SharingRelaunch.Target?
        if sharing, !isLab, SharingRelaunch.sessionActive {
            if let window = capturedWindow, let pid = window.owningApplication?.processID,
               let launchedAt = NSRunningApplication(processIdentifier: pid)?.launchDate {
                target = .window(pid: pid, id: window.windowID, launchedAt: launchedAt)
            } else if capturedWindow == nil, let display = capturedDisplay {
                target = independentPointer ? .independentDisplay(display.displayID) : .display(display.displayID)
            }
        }
        SharingRelaunch.save(target)
    }
    @MainActor func resumeAfterUpdate() {
        guard let target = SharingRelaunch.take() else { return }
        permissionRequested = true
        switch target {
        case .display(let id), .independentDisplay(let id):
            guard id == CGMainDisplayID() else {
                status = "Общий экран изменился. Откройте доступ ещё раз."; return
            }
            start(lab: false)
        case .window(let pid, let id, let launchedAt):
            let generation = connectionGeneration
            Task { @MainActor in
                let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard connectionGeneration == generation, !sharing, !starting, SharingRelaunch.sessionActive else { return }
                guard NSRunningApplication(processIdentifier: pid)?.launchDate == launchedAt,
                      let window = content?.windows.first(where: { $0.windowID == id && $0.owningApplication?.processID == pid }) else {
                    status = "Общее окно закрыто. Выберите другое окно."; return
                }
                start(lab: false, window: window)
            }
        }
    }
    func restartForPermissions() {
        let resumeKey = "continueSharingAfterPermissionRestart"
        UserDefaults.standard.set(true, forKey: resumeKey)
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.1; done; /usr/bin/open \"$2\"", "wai-remote-relaunch", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do { try helper.run(); NSApp.terminate(nil) }
        catch { UserDefaults.standard.removeObject(forKey: resumeKey); status = "Не удалось перезапустить. Закройте WAI Remote и откройте снова." }
    }
    func start(lab: Bool, window: SCWindow? = nil, independentPointer: Bool? = nil) {
        guard !sharing, !starting else { return }
        let independentPointer = !lab && window == nil && (independentPointer ?? independentPointerPreferred)
        guard !independentPointer || DesktopInputTarget.isSupported else {
            status = "Независимая мышь недоступна в этой версии macOS. Общую мышь можно включить в настройках WAI Remote."; return
        }
        refreshPermissions()
        if !lab && !screenAllowed { status = "Нужно разрешение на запись экрана"; return }
        guard let base = URL(string: gateway), RemoteInvite.isAllowedGateway(base) else {
            status = "Укажите HTTPS-сервер или адрес в локальной сети"; return
        }
        starting = true; reconnecting = false; registered = false; isLab = lab; status = "Подготовка…"; connectionGeneration = UUID()
        let generation = connectionGeneration
        let video = makeCapture(); capture = video
        Task { @MainActor in
            do {
                if lab {
                    surface = Surface(id: "lab", width: 1280, height: 800); showLab()
                    video.onLabImage = { [weak self] image in self?.labImage?.image = image }; video.startLab()
                } else {
                    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                    if let window {
                        guard WindowInputTarget.isSupported,
                              let selected = content.windows.first(where: { $0.windowID == window.windowID && $0.owningApplication?.processID == window.owningApplication?.processID }),
                              let pid = selected.owningApplication?.processID else { throw NSError(domain: "Capture", code: 2, userInfo: [NSLocalizedDescriptionKey: "Выбранное окно больше недоступно."]) }
                        guard connectionGeneration == generation else { return }
                        capturedWindow = selected; sharedWindowName = SharedWindowChoice(window: selected).name
                        injector.setWindowTarget(WindowInputTarget(pid: pid, windowID: selected.windowID))
                        surface = Surface(id: "window:\(pid):\(selected.windowID)", width: Int(selected.frame.width), height: Int(selected.frame.height))
                        try await video.startWindow(selected)
                    } else {
                    guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }), let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32) == display.displayID }) else { throw NSError(domain: "Capture", code: 1) }
                    guard connectionGeneration == generation else { return }
                    overlay = InkOverlay(screen: screen); overlay?.view.onDraw = { [weak self] type, point in self?.drawLocally(type, point) }
                    overlay?.onFinish = { [weak self] in if self?.localDrawing == true { self?.toggleLocalDraw() } }
                    overlay?.onClear = { [weak self] in self?.clearInk() }
                    surface = Surface(id: String(display.displayID), width: Int(screen.frame.width), height: Int(screen.frame.height))
                    capturedScreenFrame = screen.frame
                    capturedDisplay = display
                    self.independentPointer = independentPointer
                    injector.setIndependentPointer(independentPointer)
                    injector.bounds = CGDisplayBounds(display.displayID)
                    if independentPointer && remotePointer == nil { remotePointer = RemotePointer() }
                    injector.excludedWindows = Set([CGWindowID(overlay!.panel.windowNumber)] + (remotePointer.map { [$0.windowID] } ?? []))
                    try await video.startDisplay(display, excluding: [CGWindowID(overlay!.panel.windowNumber)])
                    }
                }
                guard connectionGeneration == generation else { video.stop(); return }
                // Validate screen permission while the owner is here, then idle
                // until a viewer connects. Each session gets a fresh SCStream.
                if !lab { video.stop(); capture = nil }
                sharing = true; starting = false; status = "Подключаем сервер…"
                rememberAccess()
                let signal = Signaling(identity: identity); signaling = signal
                var invitationCreated = false
                signal.onRelayRefresh = { [weak self] configuration in
                    guard let self, self.connectionGeneration == generation else { return }
                    self.iceConfiguration = configuration
                }
                signal.onReady = { [weak self] configuration in
                    guard let self, self.connectionGeneration == generation else { return }
                    self.iceConfiguration = configuration; self.reconnecting = false; self.registered = true
                    UserDefaults.standard.set(self.gateway, forKey: "signalingGateway")
                    self.status = self.transport?.isReady == true ? "Устройство подключено" : self.transport == nil ? "Доступ открыт" : "Соединяемся…"
                    self.detail = "Подключение нового устройства потребует вашего подтверждения."
                    if !invitationCreated { invitationCreated = true; self.newInvite() }
                }
                signal.onReconnecting = { [weak self] in
                    guard let self, self.connectionGeneration == generation else { return }
                    self.reconnecting = true; self.registered = false
                    if self.transport == nil { self.status = "Восстанавливаем связь…" }
                }
                signal.onMessage = { [weak self] object in
                    guard let self, self.connectionGeneration == generation else { return }
                    self.receiveSignal(object)
                }
                signal.onFailure = { [weak self] error in
                    guard let self, self.connectionGeneration == generation else { return }
                    self.signalingFailed(error)
                }
                var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
                components.scheme = base.scheme == "https" ? "wss" : "ws"
                components.path = base.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty ? "/signal" : "/" + base.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/signal"
                signal.connect(url: components.url!)
            } catch {
                guard connectionGeneration == generation else { video.stop(); return }
                PerformanceLog.record("capture-error", ["domain": (error as NSError).domain, "code": (error as NSError).code])
                stop(reason: "Не удалось начать показ экрана. Попробуйте открыть доступ ещё раз.", cause: "capture-start", preservingAccess: true)
            }
        }
    }
    func newInvite() {
        guard sharing else { return }
        var data = Data(count: 32); let result = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        guard result == errSecSuccess else { stop(reason: "Не удалось создать ключ приглашения", cause: "invite-randomness"); return }
        secret = data
        var url = URLComponents(string: gateway)!
        if !url.path.hasSuffix("/") { url.path += "/" }; url.query = nil
        var fragment = URLComponents(); fragment.queryItems = [URLQueryItem(name: "host", value: identity.id), URLQueryItem(name: "key", value: identity.publicKey), URLQueryItem(name: "secret", value: data.base64URL)]
        url.percentEncodedFragment = fragment.percentEncodedQuery; invite = url.url!.absoluteString
    }
    func copyInvite() { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(invite, forType: .string) }
    func openViewer() { if let url = URL(string: gateway) { NSWorkspace.shared.open(url) } }
    private func sendSignal(_ object: [String: Any]) {
        if let signalSender { signalSender(object) } else { signaling?.send(object) }
    }
    func receiveSignal(_ object: [String: Any]) {
        guard sharing, let type = object["type"] as? String, let from = object["from"] as? String else { return }
        if type == "close" {
            if pending?.id == from { pending = nil }
            if transport != nil, machine?.author == from { disconnectViewer(cause: "viewer-closed") }
            return
        }
        guard type == "offer",
              let body = object["body"] as? [String: Any], let payloadString = body["payload"] as? String,
              let payload = Data(base64URL: payloadString), let signature = body["signature"] as? String,
              let offer = try? JSONDecoder().decode(Offer.self, from: payload), offer.peerID == from,
              offer.hostID == identity.id, offer.name.utf8.count <= 100, !offer.name.isEmpty,
              offer.sdp.utf8.count <= 80_000, offer.nonce.count == 43,
              offer.replaceSessionID.map({ !$0.isEmpty && $0.utf8.count <= 128 }) ?? true,
              offer.expiresAt >= Date().timeIntervalSince1970 * 1000,
              offer.expiresAt <= (Date().timeIntervalSince1970 + 300) * 1000,
              let pub = Data(base64URL: offer.publicKey), DeviceIdentity.id(publicKeyData: pub) == from,
              DeviceIdentity.verify(signature, data: payload, domain: "wai-remote/offer/v1", publicKey: offer.publicKey),
              seenNonces[offer.nonce] == nil else { return }
        let trusted = peers.first { $0.id == from && $0.publicKey == offer.publicKey && $0.isAuthorized() }
        let proofValid = secret.map { DeviceIdentity.verifyPairingProof(body["proof"] as? String ?? "", secret: $0, payload: payload) } ?? false
        guard trusted != nil || proofValid else {
            sendSignal(["type":"reject", "to":from, "body":["reason":"new-invite-required"]]); return
        }
        // Consume every authorized offer before either rejecting or replacing a
        // session. A delayed duplicate must not become a new connection later.
        seenNonces[offer.nonce] = Date()
        let replaceableSessionID = handoffSessionID(for: trusted)
        if let requestedSessionID = offer.replaceSessionID, transport != nil || pending != nil {
            guard requestedSessionID == replaceableSessionID else {
                rejectBusy(offer, sessionID: replaceableSessionID); return
            }
            if let previous = machine?.author, previous != offer.peerID {
                sendSignal(["type": "reject", "to": previous, "body": ["reason": "session-replaced"]])
            }
            disconnectViewer(cause: "replaced")
            machine = nil
        } else if transport != nil, pending == nil, !localDrawing, machine?.author == from,
                  let trusted, isLab || !trusted.labOnly {
            // The exact same trusted device can always replace its own lingering transport
            // cleanly, without forcing a busy bounce while WebRTC finishes tearing down.
            disconnectViewer(cause: "replaced")
        }
        guard transport == nil, pending == nil else {
            rejectBusy(offer, sessionID: replaceableSessionID); return
        }
        if let trusted, isLab || !trusted.labOnly { connect(offer, permissions: trusted.permissions) }
        else if proofValid { pending = PendingPeer(offer: offer); NSApp.activate(ignoringOtherApps: true) }
        else { sendSignal(["type":"reject","to":from,"body":["reason":"new-invite-required"]]) }
    }
    private func handoffSessionID(for peer: TrustedPeer?) -> String? {
        guard !isLab, !localDrawing, pending == nil, controlAllowed,
              let peer, peer.isAuthorized(), !peer.labOnly, peer.permissions.control,
              let activePeer, activePeer.isAuthorized(), !activePeer.labOnly,
              let machine, machine.connected, machine.state.mode != .paused,
              machine.author == activePeer.id, transport != nil else { return nil }
        return machine.state.sessionID
    }
    private func rejectBusy(_ offer: Offer, sessionID: String?) {
        var payload: [String: Any] = ["hostID": identity.id, "peerID": offer.peerID, "nonce": offer.nonce]
        if let sessionID { payload["sessionID"] = sessionID }
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let signature = try? identity.sign(data, domain: "wai-remote/busy/v1") else { return }
        sendSignal(["type": "reject", "to": offer.peerID, "body": [
            "reason": "busy", "payload": data.base64URL, "signature": signature]])
    }
    func approve(control: Bool, expiresAt: Date? = nil) {
        guard let offer = pending?.offer, sharing else { return }
        if let expiresAt, !expiresAt.timeIntervalSince1970.isFinite || expiresAt <= Date() {
            status = "Выберите срок доступа в будущем"; return
        }
        pending = nil
        guard offer.expiresAt >= Date().timeIntervalSince1970 * 1000 else { return }
        let permission = Permissions(control: control && (isLab || controlAllowed), annotate: true)
        let peer = TrustedPeer(id: offer.peerID, publicKey: offer.publicKey, name: offer.name, permissions: permission, labOnly: isLab, expiresAt: expiresAt)
        var updated = peers.filter { $0.id != peer.id }; updated.append(peer)
        do { try KeyStore.save(updated, to: peersURL); peers = updated }
        catch { status = "Не удалось сохранить устройство"; return }
        PerformanceLog.record("peer-approval", ["indefinite": expiresAt == nil,
            "seconds": max(0, expiresAt?.timeIntervalSinceNow ?? 0), "control": control])
        secret = nil; invite = ""; connect(offer, permissions: permission)
    }
    func reject() { if let pending { sendSignal(["type":"reject","to":pending.id,"body":["reason":"declined"]]) }; pending = nil }
    private func connect(_ offer: Offer, permissions: Permissions) {
        guard sharing, let approved = peers.first(where: {
            $0.id == offer.peerID && $0.publicKey == offer.publicKey && $0.isAuthorized() && (isLab || !$0.labOnly)
        }) else { return }
        if !iceConfiguration.iceServers.isEmpty && iceConfiguration.expiresAt <= Date().timeIntervalSince1970 {
            sendSignal(["type": "reject", "to": offer.peerID, "body": ["reason": "network"]])
            stop(reason: "Обновляем параметры подключения…", cause: "relay-expired", preservingAccess: true); return
        }
        let permissions = Permissions(control: permissions.control, annotate: capturedWindow == nil && permissions.annotate)
        // Changing this preference affects the next viewer, never a held gesture.
        // Old display grants use the new default; an explicit Settings opt-out
        // survives relaunch. No existing peer's scope or expiry is changed.
        if !isLab, capturedDisplay != nil, independentPointer != independentPointerPreferred {
            guard !independentPointerPreferred || DesktopInputTarget.isSupported else {
                sendSignal(["type": "reject", "to": offer.peerID, "body": ["reason": "network"]])
                status = "Независимая мышь недоступна. Проверьте настройки WAI Remote."; return
            }
            independentPointer = independentPointerPreferred
            injector.setIndependentPointer(independentPointer)
            remotePointer?.hide()
            if independentPointer && remotePointer == nil { remotePointer = RemotePointer() }
            injector.excludedWindows = Set((overlay.map { [CGWindowID($0.panel.windowNumber)] } ?? []) + (remotePointer.map { [$0.windowID] } ?? []))
            PersistentAccess.save(.init(target: independentPointer ? .independentDisplay : .display), to: defaults)
        }
        PerformanceLog.record("input-mode", ["independent": independentPointer, "window": capturedWindow != nil,
            "supported": DesktopInputTarget.isSupported, "control": permissions.control && controlAllowed, "lab": isLab])
        if !isLab {
            // Match the viewer's lifetime: connection resources and network
            // workers belong to this session, not the lifetime of the app.
            factory = RTCPeerConnectionFactory(encoderFactory: ScreenVideoEncoderFactory(), decoderFactory: ScreenVideoDecoderFactory())
            capture = makeCapture()
        }
        guard let capture, sharing else { return }
        activePeer = approved
        viewerHasLocalPointer = offer.localPointer == true
        if let machine, machine.author == offer.peerID, machine.state.surface == surface {
            machine.reconnect(); _ = machine.setPermissions(permissions)
        } else { machine = SessionMachine(surface: surface, permissions: permissions, author: offer.peerID) }
        machine?.keepsLateInput = offer.lateInput == true
        _ = machine?.setSystemControlAllowed(isLab || controlAllowed)
        if !isLab && capturedWindow == nil {
            _ = machine?.setDisplays(availableDisplays())
            _ = machine?.setIndependentPointer(independentPointer)
        }
        let peer = PeerTransport(factory: factory, source: capture.source, ice: iceConfiguration); transport = peer
        connectedName = offer.name; status = "Соединяемся…"
        connectionDeadline = ProcessInfo.processInfo.systemUptime + 25
        let generation = connectionGeneration
        peer.onOpen = { [weak self, weak peer] in
            guard let self, self.transport === peer else { return }
            guard !self.expireViewerIfNeeded() else { return }
            self.connectionDeadline = nil
            self.sessionStartedAt = ProcessInfo.processInfo.systemUptime
            PerformanceLog.record("host-session-open", ["indefinite": self.activePeer?.expiresAt == nil,
                "remainingSeconds": max(0, self.activePeer?.expiresAt?.timeIntervalSinceNow ?? 0)])
            self.status = "Устройство подключено"; self.sendState(); self.sendSnapshot()
            guard self.transport === peer, self.capture === capture, self.sharing else { return }
            self.activity = ProcessInfo.processInfo.beginActivity(options: .userInteractive, reason: "WAI Remote active session")
            if !self.isLab {
                let display = self.capturedDisplay, window = self.capturedWindow
                var excluded = self.overlay.map { [CGWindowID($0.panel.windowNumber)] } ?? []
                // A desktop viewer already has an immediate OS cursor. Returning
                // its second cursor inside the video creates a delayed duplicate.
                // Keep that cursor visible to the host's owner; older/touch viewers
                // retain the captured cursor unless they explicitly opt in.
                if self.viewerHasLocalPointer && self.independentPointer, let pointer = self.remotePointer {
                    excluded.append(pointer.windowID)
                }
                self.captureStartTask = Task { @MainActor [weak self, weak peer] in
                    do {
                        try Task.checkCancellation()
                        if let window { try await capture.startWindow(window) }
                        else if let display { try await capture.startDisplay(display, excluding: excluded) }
                    } catch {
                        guard let self, self.capture === capture, self.transport === peer else { return }
                        PerformanceLog.record("capture-error", ["domain": (error as NSError).domain, "code": (error as NSError).code])
                        self.stop(reason: "Не удалось начать показ экрана. Попробуйте открыть доступ ещё раз.", cause: "capture-start", preservingAccess: true)
                    }
                }
            }
        }
        peer.onMessage = { [weak self, weak peer] data in guard let self, self.transport === peer else { return }; self.receiveInteraction(data) }
        peer.onState = { [weak self, weak peer] state in
            guard let self, self.transport === peer else { return }
            if state == .failed || state == .closed { self.disconnectViewer(cause: "transport") }
            if state == .disconnected { if let machine = self.machine { self.apply(machine.transportInterrupted()) } }
        }
        peer.answer(offer: offer.sdp) { [weak self, weak peer] result in
            guard let self, self.connectionGeneration == generation, self.transport === peer else { return }
            switch result {
            case .failure:
                self.sendSignal(["type":"reject","to":offer.peerID,"body":["reason":"network"]])
                self.disconnectViewer(cause: "negotiation"); self.status = "Не удалось установить соединение. Можно попробовать снова."
            case .success(let sdp):
                // Give DTLS/SCTP a full 20 seconds after ICE gathering finishes.
                if self.connectionDeadline != nil {
                    self.connectionDeadline = ProcessInfo.processInfo.systemUptime + 20
                }
                let answer: [String: Any] = ["hostID":self.identity.id,"peerID":offer.peerID,"nonce":offer.nonce,"sdp":sdp,"lab":self.isLab,"name":String((Host.current().localizedName ?? "Mac").prefix(60))]
                guard let data = try? JSONSerialization.data(withJSONObject: answer), let sig = try? self.identity.sign(data, domain: "wai-remote/answer/v1") else { return }
                self.sendSignal(["type":"answer","to":offer.peerID,"body":["payload":data.base64URL,"signature":sig]])
            }
        }
    }
    private func receiveInteraction(_ data: Data) {
        guard !expireViewerIfNeeded() else { return }
        guard sharing, let machine, let m = try? JSONDecoder().decode(WireMessage.self, from: data) else { return }
        let handlingStart = ProcessInfo.processInfo.systemUptime
        let effects = machine.handle(m, now: ProcessInfo.processInfo.systemUptime)
        if effects.accepted {
            if m.type == "heartbeat" { _ = transport?.send(["type": "heartbeatAck"]) }
            if m.type.hasPrefix("stroke") { if transport?.send(["type":"ink","author":machine.author,"op":m.jsonObject()]) != true { disconnectViewer(cause: "send-failed"); return } }
            apply(effects)
            if PerformanceLog.enabled && (m.type == "heartbeat" || m.type == "pointer" && m.action != "move") {
                PerformanceLog.record("input-applied", ["kind": m.type, "action": m.action ?? "", "handlingMs": (ProcessInfo.processInfo.systemUptime - handlingStart) * 1000])
                _ = transport?.send(["type": "performanceAck", "id": m.operationID])
            }
        } else {
            if PerformanceLog.enabled, let reason = effects.rejected { rejectedInput[reason, default: 0] += 1 }
            if effects.resync { sendState(); sendSnapshot() }
        }
    }
    private func apply(_ e: SessionEffects) {
        if e.stateChanged, let machine, machine.stalled || machine.state.mode == .paused {
            PerformanceLog.record("host-session-pause", ["cause": machine.state.reason])
        }
        transport?.clipboard.setEnabled(!isLab && sharing && machine?.connected == true &&
            machine?.stalled == false && machine?.state.permissions.control == true && machine?.state.mode != .paused)
        if e.releaseInput { injector.liftHeld(); remotePointer?.hide() }
        if machine?.stalled == true, let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        if e.accepted, machine?.connected == true, machine?.stalled == false, transport?.isReady == true, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInteractive, reason: "WAI Remote active session")
        }
        if let input = e.input {
            if isLab { capture?.applyLab(input) }
            else {
                injector.apply(input)
                if input.type == "pointer", let x = input.x, let y = input.y, independentPointer || injector.windowTarget != nil {
                    if remotePointer == nil { remotePointer = RemotePointer() }
                    if let target = injector.windowTarget { remotePointer?.show(InkPoint(x, y), in: target) }
                    else { remotePointer?.show(InkPoint(x, y), on: injector.bounds) }
                }
            }
        }
        if let action = e.systemAction, let kind = action.action, !isLab {
            if kind == "display", let displayID = action.key {
                switchDisplay(to: displayID)
            } else if kind == "pointerMode", let mode = action.key, capturedWindow == nil {
                setIndependentPointer(mode == "independent")
            } else {
                injector.performSystemAction(kind)
            }
        }
        if let point = e.laser {
            overlay?.view.showLaser(point); labInk?.showLaser(point)
            _ = transport?.send(["type":"laser", "point":point.jsonObject()])
        }
        if e.inkChanged { refreshInk() }
        if e.stateChanged { sendState() }
        if e.snapshot { sendSnapshot() }
    }
    private func sendState() { if let machine { _ = transport?.send(["type":"state","state":machine.state.jsonObject(),"lab":isLab]) } }
    private func sendSnapshot() {
        guard let machine, let transport else { return }
        guard transport.send(["type":"snapshotBegin","layerEpoch":machine.ink.epoch]) else { disconnectViewer(cause: "send-failed"); return }
        for stroke in machine.ink.committed {
            var metadata = stroke; metadata.points = []; metadata.complete = false
            guard transport.send(["type":"snapshotStroke","stroke":metadata.jsonObject()]) else { disconnectViewer(cause: "send-failed"); return }
            for start in stride(from: 0, to: stroke.points.count, by: 128) {
                let points = Array(stroke.points[start..<min(start+128,stroke.points.count)])
                guard transport.send(["type":"snapshotPoints","id":stroke.id,"points":points.jsonObject()]) else { disconnectViewer(cause: "send-failed"); return }
            }
        }
        guard transport.send(["type":"snapshotEnd"]) else { disconnectViewer(cause: "send-failed"); return }
    }
    private func refreshInk() { let strokes = machine?.ink.visible ?? []; overlay?.view.strokes = strokes; labInk?.strokes = strokes }
    func toggleLocalDraw() {
        guard let machine else { return }
        localDrawing.toggle(); localStrokeID = nil
        if localDrawing { apply(machine.pause(reason: "host-drawing")) } else { apply(machine.resume()) }
        overlay?.drawing = localDrawing; labInk?.onDraw = localDrawing ? { [weak self] type, point in self?.drawLocally(type, point) } : nil
    }
    private func drawLocally(_ type: String, _ point: InkPoint) {
        guard localDrawing, let machine else { return }
        if type == "strokeBegin" { localStrokeID = UUID().uuidString }
        guard let id = localStrokeID else { return }
        var message = WireMessage(type: type, state: machine.state); message.strokeID = id
        message.tool = .pen; message.color = "#2B77D1"; message.width = 4; message.points = [point]
        if machine.ink.apply(message, author: "host") { refreshInk(); _ = transport?.send(["type":"ink","author":"host","op":message.jsonObject()]) }
        if type == "strokeEnd" { localStrokeID = nil }
    }
    func clearInk() { if let machine { apply(machine.clearAllLocally()) } }
    private func makeCapture() -> VideoCapture {
        let video = VideoCapture(factory: factory)
        video.onError = { [weak self, weak video] _ in
            guard let self, self.capture === video else { return }
            self.stop(reason: "Захват экрана остановлен системой", cause: "capture-stopped", preservingAccess: true)
        }
        return video
    }
    private func stopCapture() {
        let video = capture, start = captureStartTask
        capture = nil; captureStartTask = nil
        start?.cancel()
        // A disconnect can arrive while ScreenCaptureKit is starting. Wait for
        // that start to finish before stopping its stream, even after reconnect.
        Task { @MainActor in
            await start?.value
            video?.stop()
        }
    }
    func disconnectViewer(cause: String = "owner") {
        if activePeer != nil || transport != nil {
            PerformanceLog.record("host-session-close", ["cause": cause,
                "seconds": sessionStartedAt.map { max(0, ProcessInfo.processInfo.systemUptime - $0) } ?? 0])
        }
        sessionStartedAt = nil
        remotePointer?.hide()
        connectionDeadline = nil
        injector.resetSession(); machine?.disconnect(); transport?.close(); transport = nil; connectedName = nil
        activePeer = nil
        viewerHasLocalPointer = false
        if !isLab { stopCapture() }
        localDrawing = false; overlay?.drawing = false; localStrokeID = nil; refreshInk()
        if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
        if sharing {
            status = reconnecting ? "Восстанавливаем связь…" : "Доступ открыт"
            detail = "Устройство отключено. Новое подключение возможно до закрытия доступа."
            if cause != "replaced", pending == nil, invite.isEmpty { newInvite() }
        }
    }

    func availableDisplays() -> [DisplayInfo] {
        let mainID = CGMainDisplayID()
        let list = NSScreen.screens.compactMap { screen -> DisplayInfo? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 else { return nil }
            let id = CGDirectDisplayID(number)
            return DisplayInfo(id: String(id), name: screen.localizedName,
                               width: Int(screen.frame.width), height: Int(screen.frame.height),
                               isMain: id == mainID)
        }
        return list.sorted { a, b in a.isMain != b.isMain ? a.isMain : a.name < b.name }
    }

    func setIndependentPointer(_ enabled: Bool) {
        if independentPointerPreferred != enabled {
            independentPointerPreferred = enabled
        } else {
            applyPointerPreferenceLive()
        }
    }

    private func applyPointerPreferenceLive() {
        guard sharing, !isLab, capturedWindow == nil, let display = capturedDisplay,
              independentPointer != independentPointerPreferred else { return }
        if independentPointerPreferred && !DesktopInputTarget.isSupported {
            independentPointerPreferred = false
            status = "Независимая мышь недоступна в этой версии macOS."
            return
        }
        independentPointer = independentPointerPreferred
        injector.setIndependentPointer(independentPointer)
        if independentPointer {
            if remotePointer == nil { remotePointer = RemotePointer() }
        } else {
            remotePointer?.hide()
        }
        injector.excludedWindows = Set((overlay.map { [CGWindowID($0.panel.windowNumber)] } ?? []) + (remotePointer.map { [$0.windowID] } ?? []))
        PersistentAccess.save(.init(target: independentPointer ? .independentDisplay : .display), to: defaults)
        if let machine { apply(machine.setIndependentPointer(independentPointer)) }
        if let capture, let peer = transport, peer.isReady {
            restartDisplayCapture(display: display, capture: capture, peer: peer)
        }
    }

    private func restartDisplayCapture(display: SCDisplay, capture: VideoCapture, peer: PeerTransport) {
        var excluded = overlay.map { [CGWindowID($0.panel.windowNumber)] } ?? []
        if viewerHasLocalPointer && independentPointer, let pointer = remotePointer {
            excluded.append(pointer.windowID)
        }
        let prevTask = captureStartTask
        captureStartTask = Task { @MainActor [weak self, weak peer, weak capture] in
            await prevTask?.value
            guard let self, let peer, let capture, self.capture === capture, self.transport === peer, self.sharing else { return }
            do {
                try Task.checkCancellation()
                capture.stop()
                try await capture.startDisplay(display, excluding: excluded)
            } catch {
                guard self.capture === capture, self.transport === peer else { return }
                PerformanceLog.record("capture-error", ["domain": (error as NSError).domain, "code": (error as NSError).code])
                self.stop(reason: "Не удалось переключить экран. Попробуйте снова.", cause: "capture-switch", preservingAccess: true)
            }
        }
    }

    func switchDisplay(to idString: String) {
        guard sharing, !isLab, capturedWindow == nil, idString != surface.id,
              let targetID = CGDirectDisplayID(idString),
              let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32) == targetID }) else { return }
        let generation = connectionGeneration
        Task { @MainActor [weak self] in
            guard let self, self.connectionGeneration == generation, self.sharing, !self.isLab, self.capturedWindow == nil else { return }
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
                  let display = content.displays.first(where: { $0.displayID == targetID }) else { return }
            guard self.connectionGeneration == generation, self.sharing else { return }
            self.overlay?.close()
            let newOverlay = InkOverlay(screen: screen)
            newOverlay.view.onDraw = { [weak self] type, point in self?.drawLocally(type, point) }
            newOverlay.onFinish = { [weak self] in if self?.localDrawing == true { self?.toggleLocalDraw() } }
            newOverlay.onClear = { [weak self] in self?.clearInk() }
            self.overlay = newOverlay
            self.capturedDisplay = display
            self.capturedScreenFrame = screen.frame
            self.injector.bounds = CGDisplayBounds(display.displayID)
            self.injector.excludedWindows = Set([CGWindowID(newOverlay.panel.windowNumber)] + (self.remotePointer.map { [$0.windowID] } ?? []))
            let nextSurface = Surface(id: String(display.displayID), revision: self.surface.revision + 1,
                                      width: Int(screen.frame.width), height: Int(screen.frame.height))
            self.surface = nextSurface
            if let machine = self.machine {
                _ = machine.setDisplays(self.availableDisplays())
                self.apply(machine.switchSurface(nextSurface))
            }
            if let capture = self.capture, let peer = self.transport, peer.isReady {
                self.restartDisplayCapture(display: display, capture: capture, peer: peer)
            }
        }
    }
    func forget(_ id: String) {
        if machine?.author == id { disconnectViewer(cause: "peer-revoked") }
        let updated = peers.filter { $0.id != id }
        do { try KeyStore.save(updated, to: peersURL); peers = updated }
        catch {
            // A failed durable revocation must not leave the device able to reconnect.
            stop(reason: "Не удалось сохранить отзыв. Доступ закрыт; повторите отзыв устройства.", cause: "peer-save-failed")
        }
    }
    @discardableResult private func expireViewerIfNeeded(now: Date = Date()) -> Bool {
        guard let activePeer, !activePeer.isAuthorized(at: now) else { return false }
        sendSignal(["type":"reject", "to":activePeer.id, "body":["reason":"new-invite-required"]])
        disconnectViewer(cause: "approval-expired")
        status = "Срок доступа устройства истёк"
        detail = "Для этого устройства нужно новое приглашение и ваше подтверждение."
        return true
    }
    func signalingFailed(_ error: String) {
        // Reject this connection, not the owner's consent. Older gateways also
        // report read/handshake timeouts as "authentication failed". A new
        // attempt must still answer a fresh challenge with the same device key.
        stop(reason: error, cause: "signaling-invalid", preservingAccess: true)
        resumeAfter = ProcessInfo.processInfo.systemUptime + 30
        if accessEnabled { detail = "Разрешение сохранено. Повторная проверка соединения через 30 секунд." }
    }
    func stop(reason: String = "Доступ закрыт", cause: String = "owner", preservingAccess: Bool = false) {
        if !preservingAccess {
            if accessEnabled { disableBackgroundAccess() }
            PersistentAccess.save(nil, to: defaults); accessEnabled = false; suspended = false
            if let accessActivity { ProcessInfo.processInfo.endActivity(accessActivity); self.accessActivity = nil }
        }
        resumeAfter = ProcessInfo.processInfo.systemUptime + 2
        if sharing || starting { PerformanceLog.record("host-stop", ["cause": cause, "connected": transport?.isReady == true]) }
        connectionGeneration = UUID(); sharing = false; starting = false; reconnecting = false; registered = false
        disconnectViewer(cause: "host-stop"); machine?.stop(); machine = nil
        stopCapture(); capturedDisplay = nil; capturedScreenFrame = nil; overlay?.close(); overlay = nil; labWindow?.orderOut(nil)
        injector.setWindowTarget(nil); capturedWindow = nil; sharedWindowName = nil; resizingWindow = false
        independentPointer = false; injector.excludedWindows.removeAll()
        signaling?.close(); signaling = nil; pending = nil; secret = nil; invite = ""; status = reason
        detail = accessEnabled ? "Доступ восстановится автоматически." : "Чтобы подключиться снова, откройте доступ на этом Mac."
    }
    func housekeeping(now: Date = Date()) {
        if expireViewerIfNeeded(now: now) { return }
        refreshPermissions()
        if accessEnabled && !sharing && !starting { restoreAccess() }
        if sharing, capturedWindow != nil {
            guard let frame = injector.windowTarget?.frame else {
                stop(reason: "Общее окно закрыто. Выберите другое окно.", cause: "window-closed"); return
            }
            resizeWindowIfNeeded(frame.size)
        }
        if sharing && !isLab && !screenAllowed { stop(reason: "Разрешение на экран отозвано", cause: "screen-permission-revoked"); return }
        if sharing && transport == nil && pending == nil && !iceConfiguration.iceServers.isEmpty &&
            iceConfiguration.expiresAt <= now.timeIntervalSince1970 + 60 {
            stop(reason: "Обновляем параметры подключения…", cause: "relay-expired", preservingAccess: true); return
        }
        if let deadline = connectionDeadline, ProcessInfo.processInfo.systemUptime >= deadline {
            if let author = machine?.author { sendSignal(["type":"reject","to":author,"body":["reason":"network"]]) }
            disconnectViewer(cause: "connect-timeout"); status = "Не удалось установить соединение. Можно попробовать снова."
        }
        if let machine { apply(machine.tick(now: ProcessInfo.processInfo.systemUptime)) }
        if !rejectedInput.isEmpty { PerformanceLog.record("input-rejected", rejectedInput); rejectedInput = [:] }
        if let pending, pending.offer.expiresAt < now.timeIntervalSince1970 * 1000 { reject() }
        seenNonces = seenNonces.filter { now.timeIntervalSince($0.value) < 150 }
    }
    private func resizeWindowIfNeeded(_ size: CGSize) {
        let width = Int(size.width), height = Int(size.height)
        guard !resizingWindow, width != surface.width || height != surface.height else { return }
        resizingWindow = true
        if let machine { apply(machine.pause(reason: "window-resizing")) }
        let generation = connectionGeneration, video = capture
        Task { @MainActor in
            do {
                try await video?.resizeWindow(size)
                guard self.connectionGeneration == generation else { return }
                if let machine = self.machine {
                    self.apply(machine.resizeSurface(width: width, height: height)); self.surface = machine.state.surface
                    self.apply(machine.resume())
                } else { self.surface.width = width; self.surface.height = height; self.surface.revision += 1 }
                self.resizingWindow = false
            } catch {
                guard self.connectionGeneration == generation else { return }
                self.stop(reason: "Не удалось обновить размер общего окна.", cause: "window-resize-failed")
            }
        }
    }
    func showLab() {
        if labWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
            window.title = "WAI Remote — проверочный экран"; window.isReleasedWhenClosed = false
            window.contentAspectRatio = NSSize(width: 1280,height:800)
            let root = NSView(frame: NSRect(x:0,y:0,width:960,height:600))
            let image = NSImageView(frame: root.bounds); image.imageScaling = .scaleAxesIndependently; image.autoresizingMask = [.width,.height]
            let ink = InkView(frame: root.bounds); ink.autoresizingMask = [.width,.height]
            root.addSubview(image); root.addSubview(ink); window.contentView = root
            labWindow = window; labImage = image; labInk = ink
        }
        labWindow?.center(); labWindow?.makeKeyAndOrderFront(nil)
    }
    #if DEBUG
    func setICEConfigurationForTesting(_ configuration: ICEConfiguration) {
        iceConfiguration = configuration
    }
    #endif
}
