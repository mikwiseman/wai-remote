import Foundation
import RemoteCore

final class ViewerSignaling {
    private var socket: URLSessionWebSocketTask?
    private var ping: Timer?
    private var handshakeDeadline: Timer?
    private var ready = false
    private var lastReply = ProcessInfo.processInfo.systemUptime
    private let identity: DeviceIdentity
    private let invite: RemoteInvite
    var onReady: ((ICEConfiguration) -> Void)?
    var onMessage: (([String: Any]) -> Void)?
    var onFailure: (() -> Void)?
    init(identity: DeviceIdentity, invite: RemoteInvite) { self.identity = identity; self.invite = invite }
    func connect() {
        let task = URLSession.shared.webSocketTask(with: invite.signalingURL)
        socket = task; ready = false; lastReply = ProcessInfo.processInfo.systemUptime
        task.maximumMessageSize = 131_072; task.resume(); receive(task)
        handshakeDeadline = Timer.connectionTimer(withTimeInterval: 15, repeats: false) { [weak self, weak task] _ in
            guard let self, let task, self.socket === task, !self.ready else { return }
            self.failed(task, error: NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut))
        }
        ping = Timer.connectionTimer(withTimeInterval: 20, repeats: true) { [weak self, weak task] _ in
            guard let self, let task, self.socket === task else { return }
            if ProcessInfo.processInfo.systemUptime - self.lastReply > 45 {
                self.failed(task, error: NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut))
            } else {
                self.send(["type": "ping"])
            }
        }
    }
    func send(_ object: [String: Any]) {
        guard let task = socket, let data = try? JSONSerialization.data(withJSONObject: object),
              data.count <= 131_072, let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { [weak self, weak task] error in
            if let error {
                RunLoop.main.perform(inModes: [.common]) {
                    guard let self, let task, self.socket === task else { return }
                    self.failed(task, error: error)
                }
            }
        }
    }
    private func receive(_ current: URLSessionWebSocketTask) {
        current.receive { [weak self] result in
            RunLoop.main.perform(inModes: [.common]) {
                guard let self, self.socket === current else { return }
                switch result {
                case .failure(let error): self.failed(current, error: error)
                case .success(let message):
                    self.lastReply = ProcessInfo.processInfo.systemUptime
                    let data: Data
                    switch message { case .data(let d): data = d; case .string(let s): data = Data(s.utf8); @unknown default: return }
                    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { self.onFailure?(); return }
                    if object["type"] as? String == "challenge", let nonce = object["nonce"] as? String, nonce.count <= 100 {
                        let payload = Data("viewer\n\(self.invite.hostID)\n\(self.identity.id)\n\(nonce)".utf8)
                        guard let signature = try? self.identity.sign(payload, domain: "wai-remote/signal/v1") else { self.onFailure?(); return }
                        self.send(["type": "hello", "role": "viewer", "hostID": self.invite.hostID, "peerID": self.identity.id, "publicKey": self.identity.publicKey, "signature": signature, "iceVersion": 4])
                    } else if object["type"] as? String == "ready" {
                        self.ready = true
                        self.handshakeDeadline?.invalidate(); self.handshakeDeadline = nil
                        do { self.onReady?(try ICEConfiguration.read(object)) }
                        catch { self.onFailure?(); self.close(); return }
                    }
                    else { self.onMessage?(object) }
                    if self.socket === current { self.receive(current) }
                }
            }
        }
    }
    private func failed(_ task: URLSessionWebSocketTask, error: Error) {
        guard socket === task else { return }
        PerformanceLog.record("viewer-signaling-lost", ["closeCode": task.closeCode.rawValue,
            "domain": (error as NSError).domain, "code": (error as NSError).code])
        close()
        onFailure?()
    }
    func close() {
        handshakeDeadline?.invalidate(); handshakeDeadline = nil
        ping?.invalidate(); ping = nil
        let task = socket; socket = nil
        task?.cancel(with: .goingAway, reason: nil)
    }
}
