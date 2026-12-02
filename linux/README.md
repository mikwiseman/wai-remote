# Linux host

Share an explicitly selected X11 display with the existing WAI Remote Mac or
browser viewer. This is the server host for WAI Messages; the native viewer does
not need an update. It uses the same gateway, pinned P-256 device identities,
signed SDP, encrypted WebRTC and short-lived TURN credentials as the Mac host.

The host captures only while a controller is connected. It supports mouse,
scrolling, keyboard and explicit text paste. Mac Command shortcuts map to Linux
Control shortcuts. Drawing, audio, automatic clipboard sync and file transfer
are not implemented by this host. It does not provide a Wayland or login-screen
session. Run it as the owner of the intended X11 display, never as root.

## Build and run

Go 1.26, FFmpeg with `x11grab`/`libvpx`, and `xdotool` are required.

```sh
go test -race ./...
go build -o wai-remote-host .
./wai-remote-host serve -state /private/remote-state -display :99 \
  -name 'WAI Messages' -width 1280 -height 1000
```

`serve` does not open an inbound port. Public signaling requires HTTPS, and
media uses the gateway's relay-only configuration. The state directory contains
the private device key and controller grants; keep it private and out of Git.

## Pair a controller

Generate an invitation on the host and paste it directly into the intended
owner's WAI Remote app. Do not publish it in logs or documentation.

```sh
./wai-remote-host invite -state /private/remote-state
./wai-remote-host pending -state /private/remote-state
./wai-remote-host approve -state /private/remote-state PEER_ID
```

The invitation alone does not grant control. The first connection waits for
local approval of its displayed device ID. The request must still be fresh.
Approval pins that public key and consumes the invitation secret. Future
connections from the approved controller are unattended while `serve` runs.
`revoke -state /private/remote-state PEER_ID` removes a grant and disconnects
its active controller within one second. Stop `serve` to close all access.

Input is scoped to a session, controller epoch, input epoch, geometry and
monotonic sequence. A disconnect, lost focus or missed heartbeat releases held
keys and buttons. Old input is rejected after an epoch change. Only known keys
and bounded screen coordinates are accepted; text travels on stdin, never a
shell command or log line.

## WAI Messages deployment

Build from this repository's `linux/` directory. Copy
`deploy/linux-compose.yaml` to the deployment root as `compose.yaml`, with
`linux/` next to it. Create `.data/` with mode 0700 and owner UID 1000.
The external `wai-messages-browser-display` volume must already be created by
WAI Messages. It contains the X11 socket, not browser files or credentials.

WAI Messages reserves a browser for its owner during Remote login. Background
browser scans wait until the owner selects **Я вошёл — проверить**. The
application's private `remote-invite` file holds the invitation for its Remote
button; replace it with the secret-free saved URL after pairing. The Remote
connection never grants MCP clients desktop control.

## Verification

Unit tests cover signature domains, pairing proofs, native fractional expiry,
gateway configuration, stale/replayed commands and key mapping. A build is not
proof of desktop control: connect the installed native viewer, inspect live
video, click a neutral test control, type text, release focus, reconnect, and
verify capture stops after disconnect. Do not test by submitting credentials or
sending messages.
