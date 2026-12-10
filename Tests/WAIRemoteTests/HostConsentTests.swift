import AppKit
import RemoteCore
import XCTest
@testable import WAIRemote

@MainActor
final class HostConsentTests: XCTestCase {
    func testRejectedHandshakePreservesConsentAndExplicitCloseStillRevokesIt() throws {
        let suite = "host-consent-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let consent = PersistentAccess(target: .independentDisplay)
        PersistentAccess.save(consent, to: defaults)
        var disabled = 0
        let host = HostModel(identity: DeviceIdentity(), defaults: defaults,
                             disableBackgroundAccess: { disabled += 1 })
        host.sharing = true

        host.signalingFailed("Сервер не подтвердил устройство")

        XCTAssertFalse(host.sharing, "The rejected connection must stop.")
        XCTAssertTrue(host.accessEnabled, "A gateway failure is not an owner revocation.")
        XCTAssertEqual(PersistentAccess.read(from: defaults), consent)
        XCTAssertEqual(disabled, 0, "Recovery must keep the background helper registered.")
        host.restoreAccess()
        XCTAssertFalse(host.starting, "Repeated rejection must not cause an immediate retry loop.")

        host.stop()
        XCTAssertFalse(host.accessEnabled)
        XCTAssertNil(PersistentAccess.read(from: defaults))
        XCTAssertEqual(disabled, 1)
        host.restoreAccess()
        XCTAssertFalse(host.starting, "Close Access must cancel recovery.")
    }

    func testRejectedHandshakeCannotCreateConsent() throws {
        let suite = "host-no-consent-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let host = HostModel(identity: DeviceIdentity(), defaults: defaults,
                             disableBackgroundAccess: { XCTFail("No access was registered.") })
        host.signalingFailed("Недействительные параметры подключения")
        XCTAssertFalse(host.accessEnabled)
        XCTAssertNil(PersistentAccess.read(from: defaults))
        host.restoreAccess()
        XCTAssertFalse(host.starting)
    }

    func testExpiredRelayNotifiesWaitingViewerAndIdleHousekeepingRefreshesProactively() throws {
        let suite = "host-relay-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("host-relay-\(UUID())")
        let peersURL = directory.appendingPathComponent("peers.json")
        defer { try? FileManager.default.removeItem(at: directory); defaults.removePersistentDomain(forName: suite) }

        let viewer = DeviceIdentity()
        let peer = TrustedPeer(id: viewer.id, publicKey: viewer.publicKey, name: "Viewer",
                               permissions: .init(control: true, annotate: true), labOnly: false)
        try KeyStore.save([peer], to: peersURL)
        PersistentAccess.save(.init(target: .display), to: defaults)

        var signals: [[String: Any]] = []
        let host = HostModel(identity: DeviceIdentity(), defaults: defaults, peersURL: peersURL,
                             disableBackgroundAccess: {}, signalSender: { signals.append($0) })
        defer { host.stop() }
        host.sharing = true
        host.isLab = false

        let expiredICE = try JSONDecoder().decode(ICEConfiguration.self, from: Data(#"""
        {"iceServers":[{"urls":["turn:127.0.0.1:3478?transport=tcp"],"username":"u","credential":"c"}],"iceTransportPolicy":"all","expiresAt":1}
        """#.utf8))
        host.setICEConfigurationForTesting(expiredICE)

        let offer = Offer(hostID: host.identity.id, peerID: viewer.id, publicKey: viewer.publicKey,
                          nonce: Data(repeating: 5, count: 32).base64URL,
                          expiresAt: Date().addingTimeInterval(60).timeIntervalSince1970 * 1_000,
                          name: "Viewer", sdp: "invalid test SDP")
        let payload = try JSONEncoder().encode(offer)
        host.receiveSignal(["type": "offer", "from": viewer.id, "body": [
            "payload": payload.base64URL,
            "signature": try viewer.sign(payload, domain: "wai-remote/offer/v1")
        ]])

        XCTAssertEqual(signals.last?["type"] as? String, "reject")
        XCTAssertEqual(signals.last?["to"] as? String, viewer.id)
        XCTAssertEqual((signals.last?["body"] as? [String: Any])?["reason"] as? String, "network",
                       "Waiting viewer must get a retryable network reject before the host restarts for fresh relay credentials.")
        XCTAssertFalse(host.sharing)
        XCTAssertTrue(host.accessEnabled, "Relay refresh must preserve owner consent.")

        // Also verify idle housekeeping proactively refreshes relay within 60s of expiry.
        host.sharing = true
        let soonExpiring = try JSONDecoder().decode(ICEConfiguration.self, from: Data("""
        {"iceServers":[{"urls":["turn:127.0.0.1:3478?transport=tcp"],"username":"u","credential":"c"}],"iceTransportPolicy":"all","expiresAt":\(Date().timeIntervalSince1970 + 30)}
        """.utf8))
        host.setICEConfigurationForTesting(soonExpiring)
        host.housekeeping(now: Date())
        XCTAssertFalse(host.sharing, "Idle host must proactively refresh expiring relay credentials.")
        XCTAssertTrue(host.accessEnabled)
    }
}
