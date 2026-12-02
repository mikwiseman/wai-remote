package main

import (
	"encoding/json"
	"testing"
	"time"
)

func TestIdentityDomainAndPairing(t *testing.T) {
	a, err := loadIdentity(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	b, err := loadIdentity(a.dir)
	if err != nil || a.id() != b.id() {
		t.Fatal("identity did not persist", err)
	}
	payload := []byte("signed SDP fingerprints")
	sig, _ := a.sign("wai-remote/offer/v1", payload)
	if !verify(a.public(), "wai-remote/offer/v1", payload, sig) {
		t.Fatal("valid signature rejected")
	}
	if verify(a.public(), "wai-remote/answer/v1", payload, sig) || verify(a.public(), "wai-remote/offer/v1", []byte("changed"), sig) {
		t.Fatal("unbound signature accepted")
	}
	secret := make([]byte, 32)
	proof := pairingProof(secret, payload)
	if !validProof(secret, payload, proof) || validProof(secret, []byte("changed"), proof) {
		t.Fatal("pairing proof did not bind payload")
	}
}

func TestOfferMustBeSignedFreshAndBoundToHost(t *testing.T) {
	host, _ := loadIdentity(t.TempDir())
	viewer, _ := loadIdentity(t.TempDir())
	now := time.Now()
	o := offer{HostID: host.id(), PeerID: viewer.id(), PublicKey: viewer.public(), Nonce: randomToken(32), ExpiresAt: float64(now.Add(time.Minute).UnixMilli()), Name: "Owner Mac", SDP: "v=0\r\n"}
	makeEnvelope := func() envelope {
		p, _ := json.Marshal(o)
		sig, _ := viewer.sign("wai-remote/offer/v1", p)
		return envelope{Type: "offer", From: viewer.id(), Body: body{Payload: encode(p), Signature: sig}}
	}
	if _, _, err := verifyOffer(makeEnvelope(), host.id(), now); err != nil {
		t.Fatal(err)
	}
	o.HostID = viewer.id()
	if _, _, err := verifyOffer(makeEnvelope(), host.id(), now); err == nil {
		t.Fatal("wrong host accepted")
	}
	o.HostID = host.id()
	o.ExpiresAt = float64(now.Add(-time.Second).UnixMilli())
	if _, _, err := verifyOffer(makeEnvelope(), host.id(), now); err == nil {
		t.Fatal("expired offer accepted")
	}
}

func TestInputRejectsStaleAndReplayedOperations(t *testing.T) {
	s := newState(1280, 900)
	m := operation{V: 1, Type: "pointer", SessionID: s.SessionID, ControllerEpoch: 1, InputEpoch: 1, SurfaceID: s.Surface.ID, GeometryRevision: 1, OperationID: "click", Sequence: 0, Action: "down", X: 0.5, Y: 0.5, Button: 0}
	if !s.accept(m) {
		t.Fatal("valid input rejected")
	}
	if s.accept(m) {
		t.Fatal("replayed input accepted")
	}
	m.Sequence = 1
	m.InputEpoch = 0
	if s.accept(m) {
		t.Fatal("stale input accepted")
	}
	m.InputEpoch = 1
	m.X = 1.01
	if s.accept(m) {
		t.Fatal("out-of-screen input accepted")
	}
	m.X = 0.5
	m.Modifiers = []string{"--shell"}
	if s.accept(m) {
		t.Fatal("unknown modifier accepted")
	}
}

func TestReleaseInvalidatesInFlightInput(t *testing.T) {
	s := newState(1280, 900)
	m := operation{V: 1, Type: "release", SessionID: s.SessionID, ControllerEpoch: 1, InputEpoch: 1, SurfaceID: s.Surface.ID, GeometryRevision: 1, OperationID: "release", Sequence: 0}
	if !s.accept(m) {
		t.Fatal("release rejected")
	}
	s.invalidate("focus-lost")
	m.Type = "text"
	m.Text = "private text"
	m.Sequence = 1
	if s.accept(m) {
		t.Fatal("text from old focus accepted")
	}
}

func TestKeyMappingUsesOnlyKnownKeys(t *testing.T) {
	for input, want := range map[string]string{"KeyA": "a", "Digit2": "2", "Enter": "Return", "ArrowLeft": "Left", "MetaLeft": "Control_L"} {
		if got := keyName(input); got != want {
			t.Fatalf("%s: %s != %s", input, got, want)
		}
	}
	if keyName("$(touch /tmp/no)") != "" || keyName("--window") != "" {
		t.Fatal("arbitrary command argument accepted")
	}
}

func TestGatewayReadyUsesNestedICEConfiguration(t *testing.T) {
	var m signalMessage
	if err := json.Unmarshal([]byte(`{"type":"ready","ice":{"iceServers":[{"urls":["turn:relay.example:3478"],"username":"test","credential":"example"}],"iceTransportPolicy":"relay","expiresAt":2000000000}}`), &m); err != nil {
		t.Fatal(err)
	}
	if m.ICE.Policy != "relay" || len(m.ICE.Servers) != 1 || m.ICE.ExpiresAt != 2000000000 {
		t.Fatal("gateway configuration was not read")
	}
}

func TestNativeOfferUsesFractionalMilliseconds(t *testing.T) {
	host, _ := loadIdentity(t.TempDir())
	viewer, _ := loadIdentity(t.TempDir())
	now := time.Now()
	p, _ := json.Marshal(map[string]any{"hostID": host.id(), "peerID": viewer.id(), "publicKey": viewer.public(), "nonce": randomToken(32), "expiresAt": float64(now.Add(time.Minute).UnixMilli()) + 0.25, "name": "Owner", "sdp": "v=0\r\n"})
	sig, _ := viewer.sign("wai-remote/offer/v1", p)
	if _, _, err := verifyOffer(envelope{Type: "offer", From: viewer.id(), Body: body{Payload: encode(p), Signature: sig}}, host.id(), now); err != nil {
		t.Fatal("native fractional expiry rejected", err)
	}
}
