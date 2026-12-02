// WAI Remote host for an explicitly selected Linux X11 desktop.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"net/url"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/coder/websocket"
	"github.com/coder/websocket/wsjson"
	"github.com/pion/webrtc/v4"
)

type settings struct {
	dir, gateway, display, name string
	width, height               int
}
type signalMessage struct {
	envelope
	Nonce string             `json:"nonce"`
	ICE   relayConfiguration `json:"ice"`
}
type relayConfiguration struct {
	Servers   []webrtc.ICEServer `json:"iceServers"`
	Policy    string             `json:"iceTransportPolicy"`
	ExpiresAt int64              `json:"expiresAt"`
}

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}
func run() error {
	if len(os.Args) < 2 {
		return errors.New("usage: wai-remote-host serve|invite|pending|approve|revoke [options]")
	}
	command := os.Args[1]
	f := flag.NewFlagSet(command, flag.ContinueOnError)
	var cfg settings
	f.StringVar(&cfg.dir, "state", "/data", "private identity and approved controllers")
	f.StringVar(&cfg.gateway, "gateway", "https://waiwai.is/remote/connect/", "existing WAI Remote gateway")
	f.StringVar(&cfg.display, "display", ":99", "X11 display to share")
	f.StringVar(&cfg.name, "name", "WAI Messages", "name shown in WAI Remote")
	f.IntVar(&cfg.width, "width", 1280, "capture width")
	f.IntVar(&cfg.height, "height", 900, "capture height")
	if err := f.Parse(os.Args[2:]); err != nil {
		return err
	}
	if cfg.width < 320 || cfg.height < 240 || cfg.width > 4096 || cfg.height > 4096 || len(cfg.name) == 0 || len(cfg.name) > 60 {
		return errors.New("invalid desktop configuration")
	}
	u, err := url.Parse(cfg.gateway)
	if err != nil || u.Scheme != "https" || u.Host == "" || u.User != nil || u.RawQuery != "" || u.Fragment != "" {
		return errors.New("gateway must be an HTTPS base URL")
	}
	i, err := loadIdentity(cfg.dir)
	if err != nil {
		return err
	}
	switch command {
	case "invite":
		secret := randomToken(32)
		if err = savePrivate(filepath.Join(cfg.dir, "invitation-secret"), []byte(secret)); err != nil {
			return err
		}
		u.Path = strings.TrimSuffix(u.Path, "/") + "/"
		u.Fragment = url.Values{"host": {i.id()}, "key": {i.public()}, "secret": {secret}}.Encode()
		fmt.Println(u.String())
		return nil
	case "pending":
		b, err := os.ReadFile(filepath.Join(cfg.dir, "pending.json"))
		if err != nil {
			return err
		}
		var o offer
		if json.Unmarshal(b, &o) != nil {
			return errors.New("invalid pending request")
		}
		return json.NewEncoder(os.Stdout).Encode(map[string]any{"peerID": o.PeerID, "name": o.Name, "expiresAt": o.ExpiresAt})
	case "approve":
		if f.NArg() != 1 {
			return errors.New("approve requires the displayed peer ID")
		}
		var o offer
		b, err := os.ReadFile(filepath.Join(cfg.dir, "pending.json"))
		if err != nil {
			return err
		}
		if json.Unmarshal(b, &o) != nil || o.PeerID != f.Arg(0) || o.ExpiresAt < float64(time.Now().UnixMilli()) {
			return errors.New("pending request expired or peer ID differs")
		}
		peers := trusted(cfg.dir)
		peers[o.PeerID] = o.PublicKey
		if err = saveJSON(filepath.Join(cfg.dir, "peers.json"), peers); err != nil {
			return err
		}
		_ = os.Remove(filepath.Join(cfg.dir, "invitation-secret"))
		fmt.Println("Controller approved")
		return nil
	case "revoke":
		if f.NArg() != 1 {
			return errors.New("revoke requires a peer ID")
		}
		peers := trusted(cfg.dir)
		delete(peers, f.Arg(0))
		if err = saveJSON(filepath.Join(cfg.dir, "peers.json"), peers); err != nil {
			return err
		}
		fmt.Println("Controller revoked")
		return nil
	case "serve":
		ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
		defer cancel()
		delay := time.Second
		for ctx.Err() == nil {
			started := time.Now()
			err = signalLoop(ctx, cfg, i)
			if ctx.Err() != nil {
				break
			}
			log.Print("gateway disconnected; reconnecting")
			if time.Since(started) > time.Minute {
				delay = time.Second
			}
			select {
			case <-ctx.Done():
			case <-time.After(delay):
			}
			delay = min(8*time.Second, delay*2)
		}
		return nil
	default:
		return errors.New("unknown command")
	}
}
func signalLoop(parent context.Context, cfg settings, i *identity) error {
	ctx, cancel := context.WithCancel(parent)
	defer cancel()
	u, _ := url.Parse(cfg.gateway)
	u.Scheme = "wss"
	u.Path = strings.TrimSuffix(u.Path, "/") + "/signal"
	dialCtx, dialCancel := context.WithTimeout(ctx, 15*time.Second)
	conn, _, err := websocket.Dial(dialCtx, u.String(), nil)
	dialCancel()
	if err != nil {
		return err
	}
	defer conn.CloseNow()
	conn.SetReadLimit(131072)
	send := func(v any) error {
		writeCtx, c := context.WithTimeout(ctx, 5*time.Second)
		defer c()
		return wsjson.Write(writeCtx, conn, v)
	}
	read := make(chan signalMessage)
	readErr := make(chan error, 1)
	go func() {
		for {
			var m signalMessage
			if err := wsjson.Read(ctx, conn, &m); err != nil {
				readErr <- err
				return
			}
			select {
			case read <- m:
			case <-ctx.Done():
				return
			}
		}
	}()
	var ice webrtc.Configuration
	var expires int64
	var pending *offer
	var session *remoteSession
	defer func() {
		if session != nil {
			session.close()
		}
		_ = os.Remove(filepath.Join(cfg.dir, "pending.json"))
	}()
	seen := map[string]time.Time{}
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	lastReply := time.Now()
	lastPing := time.Now()
	connect := func(o offer) error {
		if expires < time.Now().Unix() {
			return errors.New("relay credentials expired")
		}
		s, sdp, err := answerSession(ctx, o, ice, cfg.display, cfg.width, cfg.height)
		if err != nil {
			_ = send(envelope{Type: "reject", To: o.PeerID, Body: body{Reason: "network"}})
			return err
		}
		session = s
		payload, _ := json.Marshal(map[string]any{"hostID": i.id(), "peerID": o.PeerID, "nonce": o.Nonce, "sdp": sdp, "lab": false, "name": cfg.name})
		signature, err := i.sign("wai-remote/answer/v1", payload)
		if err != nil {
			s.close()
			return err
		}
		return send(envelope{Type: "answer", To: o.PeerID, Body: body{Payload: encode(payload), Signature: signature}})
	}
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case err := <-readErr:
			return err
		case <-ticker.C:
			if time.Since(lastReply) > 45*time.Second {
				return errors.New("gateway heartbeat expired")
			}
			if time.Since(lastPing) >= 20*time.Second {
				if err = send(map[string]string{"type": "ping"}); err != nil {
					return err
				}
				lastPing = time.Now()
			}
			peers := trusted(cfg.dir)
			if session != nil && (session.ctx.Err() != nil || peers[session.peerID] == "") {
				session.close()
				session = nil
			}
			if pending != nil {
				if pending.ExpiresAt < float64(time.Now().UnixMilli()) {
					pending = nil
					_ = os.Remove(filepath.Join(cfg.dir, "pending.json"))
				} else if peers[pending.PeerID] == pending.PublicKey {
					o := *pending
					pending = nil
					_ = os.Remove(filepath.Join(cfg.dir, "pending.json"))
					if err = connect(o); err != nil {
						log.Print("connection attempt failed")
					}
				}
			}
			for nonce, when := range seen {
				if time.Since(when) > 2*time.Minute {
					delete(seen, nonce)
				}
			}
		case m := <-read:
			lastReply = time.Now()
			switch m.Type {
			case "challenge":
				if len(m.Nonce) != 43 {
					return errors.New("invalid challenge")
				}
				payload := []byte("host\n" + i.id() + "\n" + i.id() + "\n" + m.Nonce)
				sig, e := i.sign("wai-remote/signal/v1", payload)
				if e != nil {
					return e
				}
				if err = send(map[string]any{"type": "hello", "role": "host", "hostID": i.id(), "peerID": i.id(), "publicKey": i.public(), "signature": sig, "iceVersion": 2}); err != nil {
					return err
				}
			case "ready", "relay":
				if m.ICE.Policy != "relay" || len(m.ICE.Servers) == 0 || len(m.ICE.Servers) > 4 || m.ICE.ExpiresAt <= time.Now().Unix() || m.ICE.ExpiresAt > time.Now().Add(2*time.Hour).Unix() {
					return errors.New("invalid relay configuration")
				}
				ice = webrtc.Configuration{ICEServers: m.ICE.Servers, ICETransportPolicy: webrtc.ICETransportPolicyRelay}
				expires = m.ICE.ExpiresAt
				log.Print("gateway ready")
			case "close":
				if session != nil && m.From == session.peerID {
					session.close()
					session = nil
				}
			case "offer":
				o, p, err := verifyOffer(m.envelope, i.id(), time.Now())
				if err != nil {
					continue
				}
				if _, ok := seen[o.Nonce]; ok {
					continue
				}
				if session != nil && session.ctx.Err() != nil {
					session.close()
					session = nil
				}
				if session != nil || pending != nil {
					_ = send(envelope{Type: "reject", To: o.PeerID, Body: body{Reason: "busy"}})
					continue
				}
				peers := trusted(cfg.dir)
				approved := peers[o.PeerID] == o.PublicKey
				secretText, _ := os.ReadFile(filepath.Join(cfg.dir, "invitation-secret"))
				secret, _ := decode(string(secretText))
				if !approved && (len(secret) != 32 || !validProof(secret, p, m.Body.Proof)) {
					continue
				}
				seen[o.Nonce] = time.Now()
				if approved {
					if err = connect(o); err != nil {
						log.Print("connection attempt failed")
					}
				} else {
					if err = saveJSON(filepath.Join(cfg.dir, "pending.json"), o); err != nil {
						return err
					}
					pending = &o
					log.Print("controller awaiting local approval")
				}
			}
		}
	}
}
