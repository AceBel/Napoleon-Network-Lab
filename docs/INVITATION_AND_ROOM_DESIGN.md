# Invitation and Room-Joining Design

Status: agreed product direction; transport details remain under investigation.
Date: 2026-12-20

## 1. Goals

Define one invitation flow that works across Android and Windows, supports a host-owned room, avoids requiring an in-app QR scanner, and can evolve from connection-information invitations to invite-code-only joining.

This document defines application-level ownership and connection bootstrap. It does not claim that internet connectivity, NAT traversal, or signaling has already been solved.

## 2. Decisions

- A room is created, owned, and managed by the host application. There is no separate authoritative room-management server.
- The host manages room lifecycle, seats, admission, player identity, and game session.
- One room supports one host and up to four clients. Clients communicate only with the host.
- **Beta requirement: no mandatory external communication service.** The host and clients exchange connection setup data directly out of band, preferably using QR display/read, with copy/paste and file exchange as fallbacks.
- QR is only a presentation/transfer format; it does not provide network reachability or NAT traversal.
- WebRTC setup requires a two-way exchange: host offer to client, then client answer to host. ICE candidate data must also be exchanged.
- No custom in-app QR scanner is a hard requirement. Use system camera/QR features where practical, and always retain text/file fallback. Windows PCs without cameras must be supported.
- The same versioned payload must work across Windows and Android, regardless of which platform hosts.
- The beta must not silently contact a third-party signaling, STUN, or TURN service or incur charges.
- Cross-network connectivity without STUN/TURN or manual network configuration is not guaranteed.
- A later release may optionally add managed signaling and/or NAT traversal if beta feedback justifies it.

## 3. Room ownership and lifecycle

The host application:
- creates and closes the room;
- generates a room identifier and invitation credential;
- accepts or rejects join requests;
- assigns and releases client seats;
- maintains up to four host-client PeerConnections;
- remains authoritative for shared game state;
- ends the game if the host terminates or disconnects in the initial version.

Each client:
- joins one host-owned room;
- maintains one connection to the host;
- sends player actions to the host;
- receives only the public state and private information intended for that player.

A signaling provider may temporarily carry signaling messages, but it must not become the source of truth for room membership or game state. Host migration and recovery after host termination are out of scope for the initial version.

## 4. Invitation and direct connection exchange

Define a versioned, platform-neutral connection payload. Do not couple it to Android package names, Windows executable paths, or libdatachannel-specific types.

Conceptual fields:
- format version and message type (offer or answer);
- room/session ID and host ID;
- creation time, expiry, and one-time nonce;
- short-lived join credential;
- SDP description and the ICE candidates required by the selected exchange mode;
- protocol compatibility information.

### Beta flow: two-way out-of-band exchange

1. Host creates the room locally. Room identity, admission, and seats remain under host control.
2. Host creates an offer for one client PeerConnection and gathers ICE candidates.
3. Host exports the offer payload as a QR code. Also provide copyable text and file export.
4. Client imports the offer via system QR feature, pasted text, or file; verifies the displayed host/room details; and confirms joining.
5. Client creates an answer, gathers ICE candidates, and exports the answer via QR, text, or file.
6. Host imports the answer and applies it to that client's PeerConnection.
7. Repeat independently for every client. The host alone admits clients and assigns seats.
8. After ICE connectivity succeeds, game DataChannel traffic flows directly between that client and the host.

Start with non-trickle ICE: wait for ICE gathering to complete before exporting each payload. This allows one complete exchange in each direction, but may increase setup time and payload size. Measure before choosing. If QR payloads are too large, text/file fallback is mandatory; segmented QR can be investigated separately.

### Invitation versus connection payload

A room invitation and a WebRTC offer are different:
- The invitation identifies the host-owned room and tells the user how to join.
- Offer/answer payloads contain time-sensitive connection negotiation data.
- A static invitation QR alone cannot complete a WebRTC connection.
- Each client needs its own offer/answer exchange.

### Network reachability limitation

Directly exchanging SDP/ICE removes the need for a signaling server, but does not remove NAT traversal requirements. Without STUN, peers may only have local host candidates or other locally available addresses. Across separate home/mobile networks, direct connectivity may fail unless usable global IPv6, router port forwarding, or another reachable path exists. TURN relay is excluded from the strict no-service beta.

Therefore:
- Same-LAN play is a useful test case when available, but it is not a prerequisite for the developer's proof of concept.
- Cross-network play is best-effort; do not promise universal connectivity.
- Do not silently fall back to paid or third-party services.
- If ordinary cross-network play becomes a beta blocker, propose an explicit later-release option for signaling/STUN/TURN.

### Platform behavior

- Both Windows and Android hosts can display QR codes.
- Neither platform is required to implement a custom QR scanner.
- Windows must support paste/import and file exchange because many PCs lack cameras.
- Android may use the standard camera/QR feature, plus paste/import.
- Invitation and offer payloads must be validated before use.

## 5. Responsibilities without an external signaling service

| Function | Owner / mechanism |
|---|---|
| Room creation, closure, identity | Host application |
| Admission, seat assignment, player list | Host application |
| Authoritative game state | Host application |
| SDP offer/answer and ICE generation | Each endpoint's WebRTC adapter |
| Offer/answer and ICE transfer | Users directly via QR, copy/paste, or file |
| NAT address discovery | Not provided in the no-service beta baseline |
| Traffic relay | Not provided in the no-service beta baseline |

WebRTC does not prescribe a signaling transport; peers only need a way to exchange signaling data. STUN/TURN address separate network reachability and relay problems. See https://webrtc.org/getting-started/peer-connections.

## 6. Future invite-code-only joining

Invite-code-only joining is not part of the no-service beta baseline. It may be considered later:

1. Host creates a room locally and generates a short code plus a separate unpredictable credential.
2. Client enters the code.
3. An optional later rendezvous/signaling mechanism resolves the code to the active host session and relays offer/answer/ICE.
4. The host application decides whether to admit the client and assigns a seat.
5. The client establishes a DataChannel to the host.
6. Game messages remain host-client; TURN is only used if an optional later network configuration requires relay.

The code is a lookup key, not proof of authorization. Credentials must be short-lived, room-scoped, and revocable.

## 7. Later-release service candidates (not beta dependencies)

Managed signaling such as Metered Realtime, a Cloudflare Durable Objects relay, or a self-operated WebSocket relay may be evaluated later if users need easier cross-network joining. None is required for beta.

Any later provider must remain a connection-bootstrap component only. It must not own rooms, seats, admission, or game state. Verify quotas, terms, credential restrictions, and TURN costs before adoption.

## 8. Platform integration

### Android
- Receive invitation data through a deep link or pasted text.
- An HTTPS Android App Link requires a domain controlled by the project and a Digital Asset Links association file. Do not assume this is available until a domain is selected and configured.
- Use the operating system's camera/QR support rather than implementing an in-app scanner.
- Use the Android Sharesheet to send invitation text or links through installed messaging apps.

### Windows
- Support pasted invitation text regardless of URI registration.
- A URI protocol handler can provide one-click opening. The current unpackaged Windows desktop distribution needs a registration approach compatible with an unpackaged desktop app.
- Parse and validate invitation data in the application, not in shell command construction.
- Copy invitation text to the clipboard; users can send it through any ordinary messaging/email application. Do not require per-messenger integration.

### Shared behavior
- Show room name/ID, host identity, platform, and expiry before joining.
- Require user confirmation before connecting.
- Reject malformed, expired, unsupported-version, or already-consumed invitations.
- Never execute commands or load arbitrary paths from invitation data.
- Avoid putting long-lived secrets in URLs, logs, analytics, or clipboard history where possible.

## 9. Security and privacy requirements

- Invitation credentials must be unpredictable, short-lived, and scoped to one room/join attempt.
- Host must authorize each join and bind the accepted connection to a seat.
- Treat invitation text and QR contents as untrusted input.
- Validate payload size and version before parsing nested data.
- Do not expose private game state through signaling metadata or room discovery.
- Avoid logging SDP, ICE candidates, credentials, or complete invitation URLs in production logs.
- A copied or forwarded invitation may be usable by another person until expiry/revocation; host admission and seat limits remain authoritative.
- Use scoped provider credentials; never embed a provider secret/API secret in the distributed client. If a publishable client key is required, restrict it as much as the provider supports and rely on host-side admission/short-lived tokens for room authorization.

## 10. Responsibilities and module boundaries

- Room lifecycle, seat management, and admission: host-management/application layer.
- Versioned invitation payload and game-message schemas: game-protocol (or a transport-independent protocol package).
- Invitation presentation and platform activation: Android/Windows UI adapters.
- SDP/ICE exchange and PeerConnection establishment: signaling/transport adapter.
- Data transport: libdatachannel candidate adapter.
- Napoleon rules, CPU decisions, and game progression: each app's Core; no game rules in the networking layer.

Keep invitation payloads independent of libdatachannel-specific types. A WebRTC bootstrap adapter may translate generic session data to SDP/ICE.

## 11. Open questions for a future optional service-enabled release

1. Does Metered's raw WebSocket JSON protocol support the exact publish/subscribe/direct-message flow needed by libdatachannel native clients without its browser/Flutter/Python SDK?
2. Can a host behind common home/mobile NATs be reached with STUN-only ICE in target environments? Which cases require TURN?
3. Can Metered's free TURN quota be confirmed in the dashboard? The public signaling and pricing pages currently disagree (20 GB vs 500 MB).
4. Should the initial QR encode a complete invitation payload or a compact URI containing a short-lived reference? Measure payload size first.
5. Which Android minimum API and Windows activation mechanism are supported by the actual release builds?
6. Which domain, if any, will be used for verified HTTPS App Links in a later release?

## 12. Validation plan

- Windows host/client local-process test on one PC to validate basic SDP/ICE and DataChannel behavior without requiring a second device.
- Windows host -> Android client using direct QR/text/file offer-answer exchange; use separate networks if available.
- Android host -> Windows client using the same exchange; use separate networks if available.
- Same-LAN tests are optional when the environment permits, not a prerequisite.
- Test available cross-network combinations with no STUN/TURN; record success and failure conditions.
- Measure SDP/ICE payload size and QR readability; verify text/file fallback.
- Test non-trickle ICE gathering-complete exchange, then assess whether trickle updates are necessary.
- Confirm beta mode makes no external signaling, STUN, or TURN requests.
- Verify invalid, expired, replayed, and revoked invitation handling.
- Verify four clients can join one host and clients never communicate directly.
- Record whether each test uses direct ICE, STUN, or TURN; do not claim universal connectivity from a single successful network.
