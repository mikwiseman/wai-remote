import XCTest
import RemoteCore
@testable import WAIRemote

@MainActor
final class InputPreferenceTests: XCTestCase {
    func testFullControlIsDefaultIncludingLegacyDisplayGrants() throws {
        let suite = "input-default-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for grant in [nil, PersistentAccess(target: .display), PersistentAccess(target: .independentDisplay)] {
            PersistentAccess.save(grant, to: defaults)
            let model = HostModel(identity: DeviceIdentity(), defaults: defaults, disableBackgroundAccess: {})
            XCTAssertFalse(model.independentPointerPreferred, "Full control is the default so Dock, menu bar, and all macOS apps work natively.")
            XCTAssertEqual(PersistentAccess.read(from: defaults), grant, "A preference must not create or revoke access.")
        }
    }

    func testExplicitIndependentPointerSettingSurvivesRelaunchWithoutChangingConsent() throws {
        let suite = "input-preference-\(UUID())", defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let grant = PersistentAccess(target: .display)
        PersistentAccess.save(grant, to: defaults)
        let host = HostModel(identity: DeviceIdentity(), defaults: defaults, disableBackgroundAccess: {})
        host.independentPointerPreferred = true
        let reopened = HostModel(identity: DeviceIdentity(), defaults: defaults, disableBackgroundAccess: {})
        XCTAssertTrue(reopened.independentPointerPreferred)
        XCTAssertEqual(PersistentAccess.read(from: defaults), grant)
        reopened.independentPointerPreferred = false
        XCTAssertFalse(HostModel(identity: DeviceIdentity(), defaults: defaults, disableBackgroundAccess: {}).independentPointerPreferred)
    }
}
