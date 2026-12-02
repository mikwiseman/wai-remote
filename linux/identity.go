package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"math/big"
	"os"
	"path/filepath"
	"time"
)

type identity struct {
	key *ecdsa.PrivateKey
	dir string
}

func encode(b []byte) string          { return base64.RawURLEncoding.EncodeToString(b) }
func decode(s string) ([]byte, error) { return base64.RawURLEncoding.DecodeString(s) }
func randomToken(n int) string {
	b := make([]byte, n)
	if _, err := rand.Read(b); err != nil {
		panic(err)
	}
	return encode(b)
}
func savePrivate(path string, b []byte) error {
	f, err := os.CreateTemp(filepath.Dir(path), ".write-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if err = f.Chmod(0600); err == nil {
		_, err = f.Write(b)
	}
	if err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(f.Name(), path)
}
func saveJSON(path string, v any) error {
	b, err := json.Marshal(v)
	if err != nil {
		return err
	}
	return savePrivate(path, b)
}
func loadIdentity(dir string) (*identity, error) {
	if err := os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	path := filepath.Join(dir, "identity.der")
	b, err := os.ReadFile(path)
	if os.IsNotExist(err) {
		key, e := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		if e != nil {
			return nil, e
		}
		b, e = x509.MarshalECPrivateKey(key)
		if e != nil {
			return nil, e
		}
		if e = savePrivate(path, b); e != nil {
			return nil, e
		}
	} else if err != nil {
		return nil, err
	}
	key, err := x509.ParseECPrivateKey(b)
	if err != nil {
		return nil, err
	}
	if key.Curve != elliptic.P256() {
		return nil, errors.New("identity must use P-256")
	}
	return &identity{key, dir}, nil
}
func (i *identity) public() string { return encode(elliptic.Marshal(i.key.Curve, i.key.X, i.key.Y)) }
func publicID(pub []byte) string   { h := sha256.Sum256(pub); return hex.EncodeToString(h[:]) }
func (i *identity) id() string     { b, _ := decode(i.public()); return publicID(b) }
func digest(domain string, payload []byte) [32]byte {
	return sha256.Sum256(append([]byte(domain+"\x00"), payload...))
}
func (i *identity) sign(domain string, payload []byte) (string, error) {
	h := digest(domain, payload)
	r, s, err := ecdsa.Sign(rand.Reader, i.key, h[:])
	if err != nil {
		return "", err
	}
	b := make([]byte, 64)
	r.FillBytes(b[:32])
	s.FillBytes(b[32:])
	return encode(b), nil
}
func verify(public, domain string, payload []byte, signature string) bool {
	pub, err := decode(public)
	if err != nil || len(pub) != 65 {
		return false
	}
	x, y := elliptic.Unmarshal(elliptic.P256(), pub)
	if x == nil {
		return false
	}
	sig, err := decode(signature)
	if err != nil || len(sig) != 64 {
		return false
	}
	h := digest(domain, payload)
	return ecdsa.Verify(&ecdsa.PublicKey{Curve: elliptic.P256(), X: x, Y: y}, h[:], new(big.Int).SetBytes(sig[:32]), new(big.Int).SetBytes(sig[32:]))
}
func pairingProof(secret, payload []byte) string {
	h := hmac.New(sha256.New, secret)
	h.Write([]byte("wai-remote/pair/v1\x00"))
	h.Write(payload)
	return encode(h.Sum(nil))
}
func validProof(secret, payload []byte, proof string) bool {
	expected, _ := decode(pairingProof(secret, payload))
	actual, err := decode(proof)
	return err == nil && hmac.Equal(expected, actual)
}

type body struct {
	Payload   string `json:"payload,omitempty"`
	Signature string `json:"signature,omitempty"`
	Proof     string `json:"proof,omitempty"`
	Reason    string `json:"reason,omitempty"`
}
type envelope struct {
	Type string `json:"type"`
	From string `json:"from,omitempty"`
	To   string `json:"to,omitempty"`
	Body body   `json:"body,omitempty"`
}
type offer struct {
	HostID    string  `json:"hostID"`
	PeerID    string  `json:"peerID"`
	PublicKey string  `json:"publicKey"`
	Nonce     string  `json:"nonce"`
	ExpiresAt float64 `json:"expiresAt"`
	Name      string  `json:"name"`
	SDP       string  `json:"sdp"`
}

func verifyOffer(e envelope, hostID string, now time.Time) (offer, []byte, error) {
	var o offer
	invalid := errors.New("invalid offer")
	if e.Type != "offer" || len(e.Body.Payload) > 120000 {
		return o, nil, invalid
	}
	p, err := decode(e.Body.Payload)
	if err != nil || json.Unmarshal(p, &o) != nil {
		return o, nil, invalid
	}
	pub, err := decode(o.PublicKey)
	nonce, nerr := decode(o.Nonce)
	if err != nil || len(pub) != 65 || nerr != nil || len(nonce) != 32 || o.PeerID != e.From || publicID(pub) != e.From || o.HostID != hostID || len(o.Name) == 0 || len(o.Name) > 100 || len(o.SDP) == 0 || len(o.SDP) > 80000 || o.ExpiresAt < float64(now.UnixMilli()) || o.ExpiresAt > float64(now.Add(2*time.Minute).UnixMilli()) || !verify(o.PublicKey, "wai-remote/offer/v1", p, e.Body.Signature) {
		return o, nil, invalid
	}
	return o, p, nil
}
func trusted(dir string) map[string]string {
	peers := map[string]string{}
	b, err := os.ReadFile(filepath.Join(dir, "peers.json"))
	if err == nil {
		_ = json.Unmarshal(b, &peers)
	}
	return peers
}
