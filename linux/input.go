package main

import (
	"context"
	"fmt"
	"math"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
	"unicode/utf16"
)

type surface struct {
	ID       string `json:"id"`
	Revision int    `json:"revision"`
	Width    int    `json:"width"`
	Height   int    `json:"height"`
}
type permissions struct {
	Control  bool `json:"control"`
	Annotate bool `json:"annotate"`
}
type hostState struct {
	SessionID       string      `json:"sessionID"`
	ControllerEpoch int         `json:"controllerEpoch"`
	InputEpoch      int         `json:"inputEpoch"`
	ModeGeneration  int         `json:"modeGeneration"`
	Mode            string      `json:"mode"`
	Permissions     permissions `json:"permissions"`
	Surface         surface     `json:"surface"`
	LayerEpoch      int         `json:"layerEpoch"`
	Reason          string      `json:"reason"`
	NextSequence    int64       `json:"nextSequence"`
}
type operation struct {
	V                int      `json:"v"`
	Type             string   `json:"type"`
	SessionID        string   `json:"sessionID"`
	ControllerEpoch  int      `json:"controllerEpoch"`
	InputEpoch       int      `json:"inputEpoch"`
	ModeGeneration   int      `json:"modeGeneration"`
	SurfaceID        string   `json:"surfaceID"`
	GeometryRevision int      `json:"geometryRevision"`
	OperationID      string   `json:"operationID"`
	Sequence         int64    `json:"sequence"`
	Action           string   `json:"action"`
	X                float64  `json:"x"`
	Y                float64  `json:"y"`
	Button           int      `json:"button"`
	DeltaX           float64  `json:"deltaX"`
	DeltaY           float64  `json:"deltaY"`
	Key              string   `json:"key"`
	Text             string   `json:"text"`
	Modifiers        []string `json:"modifiers"`
}

func newState(w, h int) hostState {
	return hostState{SessionID: randomToken(24), ControllerEpoch: 1, InputEpoch: 1, Mode: "control", Permissions: permissions{Control: true}, Surface: surface{ID: "x11", Revision: 1, Width: w, Height: h}, LayerEpoch: 1, Reason: "connected"}
}
func (s *hostState) invalidate(reason string) { s.InputEpoch++; s.NextSequence = 0; s.Reason = reason }
func (s *hostState) accept(m operation) bool {
	if m.V != 1 || m.SessionID != s.SessionID || m.ControllerEpoch != s.ControllerEpoch || m.InputEpoch != s.InputEpoch || m.SurfaceID != s.Surface.ID || m.GeometryRevision != s.Surface.Revision || m.Sequence < s.NextSequence || m.Sequence >= 1<<53 || m.OperationID == "" || len(m.OperationID) > 128 {
		return false
	}
	for _, mod := range m.Modifiers {
		if mod != "Meta" && mod != "Control" && mod != "Alt" && mod != "Shift" {
			return false
		}
	}
	switch m.Type {
	case "heartbeat", "release", "resync":
	case "pointer":
		if !s.Permissions.Control || m.ModeGeneration != s.ModeGeneration || !finite(m.X) || !finite(m.Y) || m.X < 0 || m.X > 1 || m.Y < 0 || m.Y > 1 {
			return false
		}
		switch m.Action {
		case "move":
		case "down", "up":
			if m.Button < 0 || m.Button > 2 {
				return false
			}
		case "scroll":
			if !finite(m.DeltaX) || !finite(m.DeltaY) || math.Abs(m.DeltaX) > 2000 || math.Abs(m.DeltaY) > 2000 {
				return false
			}
		default:
			return false
		}
	case "key":
		if !s.Permissions.Control || m.ModeGeneration != s.ModeGeneration || keyName(m.Key) == "" || (m.Action != "down" && m.Action != "up") {
			return false
		}
	case "text":
		if !s.Permissions.Control || m.ModeGeneration != s.ModeGeneration || m.Text == "" || strings.ContainsRune(m.Text, 0) || len(utf16.Encode([]rune(m.Text))) > 4096 {
			return false
		}
	default:
		return false
	}
	s.NextSequence = m.Sequence + 1
	return true
}
func finite(v float64) bool { return !math.IsNaN(v) && !math.IsInf(v, 0) }
func keyName(code string) string {
	if len(code) == 4 && strings.HasPrefix(code, "Key") && code[3] >= 'A' && code[3] <= 'Z' {
		return strings.ToLower(code[3:])
	}
	if len(code) == 6 && strings.HasPrefix(code, "Digit") && code[5] >= '0' && code[5] <= '9' {
		return code[5:]
	}
	return map[string]string{"Enter": "Return", "Tab": "Tab", "Escape": "Escape", "Backspace": "BackSpace", "Delete": "Delete", "Space": "space", "ArrowLeft": "Left", "ArrowRight": "Right", "ArrowUp": "Up", "ArrowDown": "Down", "Home": "Home", "End": "End", "PageUp": "Prior", "PageDown": "Next", "ShiftLeft": "Shift_L", "ShiftRight": "Shift_R", "ControlLeft": "Control_L", "ControlRight": "Control_R", "MetaLeft": "Control_L", "MetaRight": "Control_R", "AltLeft": "Alt_L", "AltRight": "Alt_R", "Minus": "minus", "Equal": "equal", "BracketLeft": "bracketleft", "BracketRight": "bracketright", "Backslash": "backslash", "Semicolon": "semicolon", "Quote": "apostrophe", "Backquote": "grave", "Comma": "comma", "Period": "period", "Slash": "slash", "CapsLock": "Caps_Lock", "F1": "F1", "F2": "F2", "F3": "F3", "F4": "F4", "F5": "F5", "F6": "F6", "F7": "F7", "F8": "F8", "F9": "F9", "F10": "F10", "F11": "F11", "F12": "F12"}[code]
}

type desktopInput struct {
	display string
	keys    map[string]bool
	buttons map[int]bool
}

func newInput(display string) *desktopInput {
	return &desktopInput{display: display, keys: map[string]bool{}, buttons: map[int]bool{}}
}
func (i *desktopInput) run(stdin string, args ...string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, "xdotool", args...)
	cmd.Env = append(os.Environ(), "DISPLAY="+i.display)
	if stdin != "" {
		cmd.Stdin = strings.NewReader(stdin)
	}
	// Never log command input: it may contain a password or other private text.
	return cmd.Run()
}
func (i *desktopInput) release() {
	for key := range i.keys {
		_ = i.run("", "keyup", key)
	}
	for button := range i.buttons {
		_ = i.run("", "mouseup", strconv.Itoa(button))
	}
	clear(i.keys)
	clear(i.buttons)
}
func (i *desktopInput) apply(m operation, s hostState) error {
	switch m.Type {
	case "text":
		i.release()
		return i.run(m.Text, "type", "--clearmodifiers", "--delay", "0", "--file", "-")
	case "key":
		key := keyName(m.Key)
		if key == "" {
			return fmt.Errorf("unsupported key")
		}
		// Map the Mac command modifier to the Linux control shortcuts.
		wanted := map[string]bool{}
		for _, mod := range m.Modifiers {
			wanted[map[string]string{"Meta": "Control_L", "Control": "Control_L", "Alt": "Alt_L", "Shift": "Shift_L"}[mod]] = true
		}
		for _, mod := range []string{"Control_L", "Alt_L", "Shift_L"} {
			if wanted[mod] && !i.keys[mod] {
				if err := i.run("", "keydown", mod); err != nil {
					return err
				}
				i.keys[mod] = true
			} else if !wanted[mod] && i.keys[mod] && mod != key {
				_ = i.run("", "keyup", mod)
				delete(i.keys, mod)
			}
		}
		if m.Action == "down" {
			i.keys[key] = true
			return i.run("", "keydown", key)
		}
		delete(i.keys, key)
		return i.run("", "keyup", key)
	case "pointer":
		args := []string{"mousemove", strconv.Itoa(int(m.X * float64(s.Surface.Width-1))), strconv.Itoa(int(m.Y * float64(s.Surface.Height-1)))}
		switch m.Action {
		case "down":
			i.buttons[m.Button+1] = true
			args = append(args, "mousedown", strconv.Itoa(m.Button+1))
		case "up":
			delete(i.buttons, m.Button+1)
			args = append(args, "mouseup", strconv.Itoa(m.Button+1))
		case "scroll":
			for axis, delta := range []float64{m.DeltaY, m.DeltaX} {
				if delta == 0 {
					continue
				}
				button := 4 + axis*2
				if delta > 0 {
					button++
				}
				count := min(20, max(1, int(math.Abs(delta)/40)))
				args = append(args, "click", "--repeat", strconv.Itoa(count), "--delay", "0", strconv.Itoa(button))
			}
		}
		return i.run("", args...)
	}
	return nil
}
