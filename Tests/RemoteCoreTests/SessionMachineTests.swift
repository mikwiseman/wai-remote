import XCTest
@testable import RemoteCore

final class SessionMachineTests: XCTestCase {
    func testWindowResizeRejectsQueuedCoordinatesAndKeepsTheSession() {
        let host = machine()
        let queued = pointer(host.state), session = host.state.sessionID
        let effects = host.resizeSurface(width: 800, height: 600)
        XCTAssertTrue(effects.releaseInput)
        XCTAssertEqual(host.state.surface.width, 800)
        XCTAssertEqual(host.state.surface.height, 600)
        XCTAssertEqual(host.state.sessionID, session)
        XCTAssertNil(host.handle(queued, now: 1).input)
        XCTAssertNotNil(host.handle(pointer(host.state), now: 2).input)
        XCTAssertFalse(host.resizeSurface(width: 800, height: 600).stateChanged)
    }
    func testSystemPermissionCanReturnWithoutLosingTheOwnersGrant() {
        let host = machine()
        let queued = pointer(host.state)
        XCTAssertTrue(host.setSystemControlAllowed(false).releaseInput)
        XCTAssertFalse(host.state.permissions.control)
        XCTAssertNil(host.handle(queued, now: 1).input)
        XCTAssertTrue(host.setSystemControlAllowed(true).stateChanged)
        XCTAssertTrue(host.state.permissions.control)
        XCTAssertNotNil(host.handle(pointer(host.state), now: 2).input)
        XCTAssertFalse(host.setSystemControlAllowed(true).stateChanged)
    }
    func testSystemGrantNeverPromotesAViewOnlyConnection() {
        let host = machine(.init(control: false, annotate: true))
        _ = host.setSystemControlAllowed(false)
        _ = host.setSystemControlAllowed(true)
        XCTAssertFalse(host.state.permissions.control)
        XCTAssertNil(host.handle(pointer(host.state), now: 1).input)
        _ = host.setPermissions(.init(control: true, annotate: true))
        _ = host.setSystemControlAllowed(false)
        _ = host.setPermissions(.init(control: false, annotate: true))
        _ = host.setSystemControlAllowed(true)
        XCTAssertFalse(host.state.permissions.control, "A revoked owner grant must stay revoked after macOS permission returns.")
    }
    func testTransportInterruptionLiftsHeldInputAndKeepsLateInputAndLocalPause() {
        let host = machine(); host.keepsLateInput = true
        let queued = pointer(host.state), epoch = host.state.inputEpoch
        let interrupted = host.transportInterrupted()
        XCTAssertTrue(interrupted.releaseInput)
        XCTAssertTrue(interrupted.stateChanged)
        XCTAssertTrue(host.stalled)
        XCTAssertEqual(host.state.inputEpoch, epoch, "The ordered channel may still deliver input sent before the interruption.")
        XCTAssertEqual(host.state.mode, .control)
        XCTAssertFalse(host.transportInterrupted().releaseInput)
        let late = host.handle(queued, now: 1)
        XCTAssertEqual(late.input?.action, "down", "Input that arrives after the path recovers is delivered, in order.")
        XCTAssertTrue(late.stateChanged)
        XCTAssertFalse(host.stalled)
        _ = host.pause(reason: "host-drawing")
        _ = host.transportInterrupted()
        XCTAssertEqual(host.state.mode, .paused)
        XCTAssertFalse(host.handle(pointer(host.state), now: 3).accepted)
    }
    private func machine(_ permissions: Permissions = .init()) -> SessionMachine {
        SessionMachine(surface: .init(id: "display-1", width: 1920, height: 1080), permissions: permissions)
    }
    private func pointer(_ s: HostState) -> WireMessage {
        var m = WireMessage(type: "pointer", state: s); m.action = "down"; m.button = 0; m.x = 0.5; m.y = 0.5
        return m
    }
    func testDrawingCannotClickUnderlyingApplication() {
        let host = machine()
        var draw = WireMessage(type: "mode", state: host.state); draw.mode = .draw; draw.modeGeneration += 1
        let change = host.handle(draw, now: 1)
        XCTAssertTrue(change.releaseInput)
        XCTAssertEqual(host.state.mode, .draw)
        XCTAssertNil(host.handle(pointer(host.state), now: 1.01).input)
    }
    func testAnnotateOnlyDeviceCannotInjectInput() {
        let host = machine(.init(control: false, annotate: true))
        XCTAssertNil(host.handle(pointer(host.state), now: 1).input)
    }
    func testStallLiftsHeldInputButDeliversLateInputInOrder() {
        let host = machine(); host.keepsLateInput = true
        let oldState = host.state
        XCTAssertNotNil(host.handle(pointer(oldState), now: 1).input)
        var heartbeat = WireMessage(type: "heartbeat", state: oldState); heartbeat.sequence = 1
        var up = pointer(oldState); up.sequence = 2; up.action = "up"
        let stall = host.tick(now: 3.01)
        XCTAssertTrue(stall.releaseInput, "A silent viewer must not leave a button or key held.")
        XCTAssertTrue(stall.stateChanged)
        XCTAssertTrue(host.stalled)
        XCTAssertEqual(host.state.inputEpoch, oldState.inputEpoch)
        XCTAssertEqual(host.state.nextSequence, 1)
        XCTAssertFalse(host.tick(now: 4).releaseInput)
        let resumed = host.handle(heartbeat, now: 5.3)
        XCTAssertTrue(resumed.accepted)
        XCTAssertTrue(resumed.stateChanged)
        XCTAssertFalse(host.stalled)
        XCTAssertEqual(host.handle(up, now: 5.4).input?.action, "up", "A click sent before the uplink stalled must arrive, not vanish.")
        XCTAssertFalse(host.handle(up, now: 5.5).accepted, "Replays stay rejected.")
    }
    func testViewersWithoutLateInputStillGetANewEpochOnEveryStall() {
        // Older viewers wait for a new epoch after their own transport loss.
        // A same-epoch stall would leave them connected but silently dropping input.
        let host = machine()
        let epoch = host.state.inputEpoch
        XCTAssertTrue(host.handle(WireMessage(type: "heartbeat", state: host.state), now: 1).accepted)
        XCTAssertTrue(host.tick(now: 3.1).releaseInput)
        XCTAssertEqual(host.state.inputEpoch, epoch + 1)
        XCTAssertTrue(host.handle(WireMessage(type: "heartbeat", state: host.state), now: 4).accepted)
        XCTAssertTrue(host.tick(now: 6.1).stateChanged)
        XCTAssertEqual(host.state.inputEpoch, epoch + 2, "Silent again after resuming: another epoch.")
        host.keepsLateInput = true
        XCTAssertTrue(host.handle(WireMessage(type: "heartbeat", state: host.state), now: 7).accepted)
        XCTAssertTrue(host.tick(now: 9.1).stateChanged)
        XCTAssertEqual(host.state.inputEpoch, epoch + 2, "Viewers that resume on any state keep their late input.")
    }
    func testLocalDrawingCannotBeOverriddenByRemoteModeChange() {
        let host = machine()
        _ = host.pause(reason: "local-drawing")
        var resume = WireMessage(type: "mode", state: host.state); resume.mode = .control; resume.modeGeneration += 1
        XCTAssertFalse(host.handle(resume, now: 1).accepted)
        XCTAssertEqual(host.state.mode, .paused)
    }
    func testStoppedSessionRejectsEveryPacket() {
        let host = machine(); let packet = pointer(host.state); host.stop()
        XCTAssertFalse(host.handle(packet, now: 1).accepted)
    }
    func testWrongGeometryAndReplayAreRejected() {
        let host = machine()
        var bad = pointer(host.state); bad.geometryRevision += 1
        XCTAssertFalse(host.handle(bad, now: 1).accepted)
        let valid = pointer(host.state)
        XCTAssertTrue(host.handle(valid, now: 1).accepted)
        XCTAssertFalse(host.handle(valid, now: 1.1).accepted)
    }
    func testOutOfBoundsAndNonFinitePointsAreRejected() {
        let host = machine()
        var bad = pointer(host.state); bad.x = 1.1
        XCTAssertNil(host.handle(bad, now: 1).input)
        bad.x = .nan; XCTAssertNil(host.handle(bad, now: 1).input)
    }
    func testRejectionsNameTheCheckThatFailed() {
        let host = machine(.init(control: false, annotate: true))
        let stale = pointer(host.state)
        XCTAssertEqual(host.handle(stale, now: 1).rejected, "permission")
        _ = host.setPermissions(.init())
        XCTAssertEqual(host.handle(stale, now: 1).rejected, "epoch")
        var wrongSurface = pointer(host.state); wrongSurface.geometryRevision += 1
        XCTAssertEqual(host.handle(wrongSurface, now: 1).rejected, "geometry")
        var otherSession = pointer(host.state); otherSession.sessionID = "other"
        XCTAssertEqual(host.handle(otherSession, now: 1).rejected, "session")
        let accepted = pointer(host.state)
        XCTAssertNil(host.handle(accepted, now: 1).rejected)
        XCTAssertEqual(host.handle(accepted, now: 1.1).rejected, "sequence")
        var draw = WireMessage(type: "mode", state: host.state); draw.sequence = 1; draw.mode = .draw; draw.modeGeneration += 1
        XCTAssertTrue(host.handle(draw, now: 1.2).accepted)
        var click = pointer(host.state); click.sequence = 2; click.modeGeneration = 1
        XCTAssertEqual(host.handle(click, now: 1.3).rejected, "mode")
        var stroke = WireMessage(type: "strokeAppend", state: host.state); stroke.sequence = 2; stroke.modeGeneration = 1; stroke.strokeID = "unknown"
        XCTAssertEqual(host.handle(stroke, now: 1.4).rejected, "ink")
        var bad = WireMessage(type: "teleport", state: host.state); bad.sequence = 2
        XCTAssertEqual(host.handle(bad, now: 1.5).rejected, "invalid")
        host.stop()
        XCTAssertEqual(host.handle(click, now: 2).rejected, "stopped")
    }
    func testABurstOfStaleMessagesGetsOneResync() {
        let host = machine()
        let old = host.state
        let stale = (0..<500).map { index -> WireMessage in
            var move = pointer(old); move.action = "move"; move.sequence = index; return move
        }
        _ = host.resizeSurface(width: 800, height: 600)
        XCTAssertEqual(stale.filter { host.handle($0, now: 1).resync }.count, 1, "One state and ink snapshot answers the whole burst.")
        XCTAssertFalse(host.handle(WireMessage(type: "heartbeat", state: old), now: 1.1).resync)
        XCTAssertTrue(host.handle(WireMessage(type: "heartbeat", state: host.state), now: 1.2).accepted)
        XCTAssertTrue(host.handle(stale[0], now: 1.3).resync, "After the viewer caught up, a new stale message is answered again.")
    }

    func testSystemActionsRequireControlAndValidateAllowedActionsAndTargets() {
        let viewOnly = machine(.init(control: false, annotate: true))
        var denied = WireMessage(type: "systemAction", state: viewOnly.state); denied.action = "dock"
        let deniedEffect = viewOnly.handle(denied, now: 1)
        XCTAssertFalse(deniedEffect.accepted)
        XCTAssertEqual(deniedEffect.rejected, "permission")
        XCTAssertNil(deniedEffect.systemAction)

        let host = machine()
        var dock = WireMessage(type: "systemAction", state: host.state); dock.action = "dock"
        let dockEffect = host.handle(dock, now: 1)
        XCTAssertTrue(dockEffect.accepted)
        XCTAssertEqual(dockEffect.systemAction?.action, "dock")

        var display = WireMessage(type: "systemAction", state: host.state); display.action = "display"; display.key = "2"
        XCTAssertEqual(host.handle(display, now: 1.1).systemAction?.key, "2")

        var badDisplay = WireMessage(type: "systemAction", state: host.state); badDisplay.action = "display"; badDisplay.key = ""
        XCTAssertFalse(host.handle(badDisplay, now: 1.2).accepted)

        var pointerMode = WireMessage(type: "systemAction", state: host.state); pointerMode.action = "pointerMode"; pointerMode.key = "independent"
        XCTAssertEqual(host.handle(pointerMode, now: 1.3).systemAction?.key, "independent")

        var badMode = WireMessage(type: "systemAction", state: host.state); badMode.action = "pointerMode"; badMode.key = "other"
        XCTAssertFalse(host.handle(badMode, now: 1.4).accepted)

        var forbidden = WireMessage(type: "systemAction", state: host.state); forbidden.action = "shutdown"
        XCTAssertFalse(host.handle(forbidden, now: 1.5).accepted)

        var draw = WireMessage(type: "mode", state: host.state); draw.mode = .draw; draw.modeGeneration += 1
        XCTAssertTrue(host.handle(draw, now: 1.6).accepted)
        var whileDrawing = WireMessage(type: "systemAction", state: host.state); whileDrawing.action = "spotlight"
        let drawRejected = host.handle(whileDrawing, now: 1.7)
        XCTAssertFalse(drawRejected.accepted)
        XCTAssertEqual(drawRejected.rejected, "mode")
    }

    func testSwitchSurfaceInvalidatesEpochAndClearsPreviousDisplayCoordinates() throws {
        let host = machine()
        let oldClick = pointer(host.state)
        let displays = [DisplayInfo(id: "1", name: "Built-in", width: 1512, height: 982, isMain: true),
                        DisplayInfo(id: "2", name: "Studio Display", width: 2560, height: 1440, isMain: false)]
        XCTAssertTrue(host.setDisplays(displays).stateChanged)
        XCTAssertTrue(host.setIndependentPointer(true).releaseInput)
        let switched = host.switchSurface(Surface(id: "2", revision: 2, width: 2560, height: 1440))
        XCTAssertTrue(switched.releaseInput)
        XCTAssertEqual(host.state.surface.id, "2")
        XCTAssertEqual(host.state.displays, displays)
        XCTAssertEqual(host.state.independentPointer, true)
        XCTAssertNil(host.handle(oldClick, now: 1).input)
        XCTAssertNotNil(host.handle(pointer(host.state), now: 2).input)

        // Legacy JSON without new optional fields still decodes cleanly.
        let legacyJSON = Data(#"{"sessionID":"s","controllerEpoch":1,"inputEpoch":1,"modeGeneration":0,"mode":"control","permissions":{"control":true,"annotate":true},"surface":{"id":"1","revision":1,"width":1920,"height":1080},"layerEpoch":1,"reason":"ok","nextSequence":0}"#.utf8)
        let decoded = try JSONDecoder().decode(HostState.self, from: legacyJSON)
        XCTAssertNil(decoded.displays)
        XCTAssertNil(decoded.independentPointer)
    }
}
