package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net"
	"os/exec"
	"sync"
	"time"

	"github.com/pion/rtp"
	"github.com/pion/webrtc/v4"
)

type remoteSession struct {
	peerID string
	pc     *webrtc.PeerConnection
	ctx    context.Context
	cancel context.CancelFunc
	once   sync.Once
}

func (s *remoteSession) close() { s.once.Do(func() { s.cancel(); _ = s.pc.Close() }) }

func answerSession(parent context.Context, o offer, ice webrtc.Configuration, display string, w, h int) (*remoteSession, string, error) {
	engine := &webrtc.MediaEngine{}
	codec := webrtc.RTPCodecCapability{MimeType: webrtc.MimeTypeH264, ClockRate: 90000, SDPFmtpLine: "level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e020", RTCPFeedback: []webrtc.RTCPFeedback{{Type: "nack"}, {Type: "nack", Parameter: "pli"}}}
	if err := engine.RegisterCodec(webrtc.RTPCodecParameters{RTPCodecCapability: codec, PayloadType: 102}, webrtc.RTPCodecTypeVideo); err != nil {
		return nil, "", err
	}
	pc, err := webrtc.NewAPI(webrtc.WithMediaEngine(engine)).NewPeerConnection(ice)
	if err != nil {
		return nil, "", err
	}
	ctx, cancel := context.WithCancel(parent)
	s := &remoteSession{peerID: o.PeerID, pc: pc, ctx: ctx, cancel: cancel}
	ok := false
	defer func() {
		if !ok {
			s.close()
		}
	}()
	track, err := webrtc.NewTrackLocalStaticRTP(codec, "screen", "wai-remote")
	if err != nil {
		return nil, "", err
	}
	sender, err := pc.AddTrack(track)
	if err != nil {
		return nil, "", err
	}
	go func() {
		b := make([]byte, 1500)
		for {
			if _, _, err := sender.Read(b); err != nil {
				return
			}
		}
	}()
	var channelOnce sync.Once
	pc.OnDataChannel(func(dc *webrtc.DataChannel) {
		if dc.Label() != "interaction" {
			_ = dc.Close()
			return
		}
		claimed := false
		channelOnce.Do(func() { claimed = true })
		if !claimed {
			_ = dc.Close()
			return
		}
		in := make(chan []byte, 128)
		dc.OnMessage(func(m webrtc.DataChannelMessage) {
			if !m.IsString || len(m.Data) > 32768 {
				return
			}
			data := append([]byte(nil), m.Data...)
			select {
			case in <- data:
			case <-ctx.Done():
			default:
				go s.close()
			}
		})
		dc.OnClose(func() { go s.close() })
		dc.OnOpen(func() {
			go s.interact(dc, in, display, w, h)
			go func() {
				if err := capture(ctx, track, display, w, h); err != nil && ctx.Err() == nil {
					log.Print("screen capture stopped")
					s.close()
				}
			}()
		})
	})
	pc.OnConnectionStateChange(func(state webrtc.PeerConnectionState) {
		switch state {
		case webrtc.PeerConnectionStateFailed, webrtc.PeerConnectionStateClosed, webrtc.PeerConnectionStateDisconnected:
			go s.close()
		case webrtc.PeerConnectionStateConnected:
			log.Print("viewer connected")
		}
	})
	if err = pc.SetRemoteDescription(webrtc.SessionDescription{Type: webrtc.SDPTypeOffer, SDP: o.SDP}); err != nil {
		return nil, "", err
	}
	answer, err := pc.CreateAnswer(nil)
	if err != nil {
		return nil, "", err
	}
	gathered := webrtc.GatheringCompletePromise(pc)
	if err = pc.SetLocalDescription(answer); err != nil {
		return nil, "", err
	}
	select {
	case <-gathered:
	case <-time.After(15 * time.Second):
		return nil, "", errors.New("ICE gathering timed out")
	case <-ctx.Done():
		return nil, "", ctx.Err()
	}
	if pc.LocalDescription() == nil {
		return nil, "", errors.New("missing answer")
	}
	ok = true
	// An unanswered attempt must not reserve the desktop forever.
	go func() {
		select {
		case <-time.After(25 * time.Second):
			if pc.ConnectionState() != webrtc.PeerConnectionStateConnected {
				s.close()
			}
		case <-ctx.Done():
		}
	}()
	return s, pc.LocalDescription().SDP, nil
}
func (s *remoteSession) interact(dc *webrtc.DataChannel, in <-chan []byte, display string, w, h int) {
	input := newInput(display)
	defer input.release()
	state := newState(w, h)
	send := func(v any) {
		b, _ := json.Marshal(v)
		if dc.BufferedAmount() > 128000 || dc.SendText(string(b)) != nil {
			go s.close()
		}
	}
	sendState := func() { send(map[string]any{"type": "state", "state": state, "lab": false}) }
	sendState()
	send(map[string]string{"type": "snapshotBegin"})
	send(map[string]string{"type": "snapshotEnd"})
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	last := time.Now()
	stalled := false
	for {
		select {
		case <-s.ctx.Done():
			return
		case <-ticker.C:
			if time.Since(last) > 3*time.Second && !stalled {
				input.release()
				state.invalidate("connection-stalled")
				sendState()
				stalled = true
			}
			if time.Since(last) > 15*time.Second {
				go s.close()
				return
			}
		case data := <-in:
			var m operation
			if json.Unmarshal(data, &m) != nil {
				continue
			}
			if !state.accept(m) {
				if m.Type != "heartbeat" {
					sendState()
				}
				continue
			}
			last = time.Now()
			stalled = false
			switch m.Type {
			case "heartbeat":
				send(map[string]string{"type": "heartbeatAck"})
			case "release", "resync":
				input.release()
				state.invalidate("focus-lost")
				sendState()
			default:
				if err := input.apply(m, state); err != nil {
					input.release()
					state.invalidate("input-unavailable")
					sendState()
				}
			}
		}
	}
}
func capture(ctx context.Context, track *webrtc.TrackLocalStaticRTP, display string, w, h int) error {
	// The encoder's plaintext RTP stays on this container's loopback interface.
	// Pion applies the negotiated SSRC/payload type and encrypts the external stream.
	socket, err := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if err != nil {
		return err
	}
	defer socket.Close()
	target := fmt.Sprintf("rtp://127.0.0.1:%d?pkt_size=1200", socket.LocalAddr().(*net.UDPAddr).Port)
	cmd := exec.CommandContext(ctx, "ffmpeg", "-hide_banner", "-loglevel", "error", "-nostdin", "-f", "x11grab", "-framerate", "15", "-video_size", fmt.Sprintf("%dx%d", w, h), "-draw_mouse", "1", "-i", display, "-an", "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency", "-profile:v", "baseline", "-level:v", "3.2", "-threads", "2", "-b:v", "1600k", "-g", "30", "-keyint_min", "30", "-sc_threshold", "0", "-pix_fmt", "yuv420p", "-f", "rtp", target)
	if err = cmd.Start(); err != nil {
		return err
	}
	done := make(chan error, 1)
	go func() { done <- cmd.Wait() }()
	defer func() { _ = cmd.Process.Kill() }()
	first := true
	buffer := make([]byte, 1600)
	for {
		if ctx.Err() != nil {
			return nil
		}
		_ = socket.SetReadDeadline(time.Now().Add(time.Second))
		n, _, err := socket.ReadFromUDP(buffer)
		if err != nil {
			select {
			case e := <-done:
				if e != nil {
					return e
				}
				return errors.New("encoder exited")
			default:
			}
			if e, ok := err.(net.Error); ok && e.Timeout() {
				continue
			}
			return err
		}
		var packet rtp.Packet
		if err = packet.Unmarshal(buffer[:n]); err != nil {
			return err
		}
		if err = track.WriteRTP(&packet); err != nil {
			return err
		}
		if first {
			log.Printf("screen stream started: %dx%d H264", w, h)
			first = false
		}
	}
}
