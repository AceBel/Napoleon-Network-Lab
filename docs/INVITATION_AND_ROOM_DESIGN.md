# Invitation and Room-Joining Design

Status: agreed product direction; transport details remain under investigation.
Date: 2026-12-20

## 1. Goals

Define one invitation flow that works across Android and Windows, supports a host-owned room, avoids requiring an in-app QR scanner, and can evolve from connection-information invitations to invite-code-only joining.

This document defines application-level ownership and connection bootstrap. It does not claim that internet connectivity, NAT traversal, or signaling has already been solved.

## 2. Decisions

- A room is created, owned, and managed by the host application. There is no separate authoritative room-management server.
- The host application manages the room lifecycle, seats, admission, player identity, and game session.
- A room supports one host and up to four clients (five players total).
- The network topology is a star: every client connects only to the host. There are no client-to-client connections.
- The initial release may share an invitation link or invitation text containing bootstrap information.
- The same invitation content may be rendered as a QR code. QR is only an encoding/presentation format, not a separate connection mechanism.
- Neither Android nor Windows needs an in-app QR scanner for the initial release.
- Android may use the system camera/QR feature. Windows supports pasted invitation text and may later register a URI handler.
- The long-term target is joining by a short invite code alone. The code resolves connection bootstrap information for the currently active host room; it does not transfer room ownership to an external service.
- The invitation and room-join model must be platform-neutral. Android and Windows must be able to host and join each other.
- No paid external service is mandatory. LAN and out-of-band signaling paths should remain possible.
- External infrastructure, if used, is limited to connection bootstrap/signaling and optional NAT traversal. It does not own rooms, seats, player admission, or game state.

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

## 4. Invitation formats

The application should define a versioned, platform-neutral invitation payload before selecting a final URI syntax.

Conceptual fields:
- invitation format version;
- room identifier;
- host/session identifier;
- creation and expiration time;
- short-lived join credential or nonce;
- bootstrap method and the data needed by that method;
- optional protocol compatibility information.

The payload must not depend on Android package names, Windows executable paths, or platform-specific serialization.

### Initial user-facing paths

1. **Open invitation link**: launch the installed Napoleon app when a handler is registered, then show a confirmation screen before connecting.
2. **Paste invitation text**: user copies the invitation from chat/email and pastes it into the join screen. This is the dependable cross-platform fallback.
3. **Display invitation QR**: host displays a QR representation of the same invitation. The QR does not require an in-app scanner.

The host application can generate the invitation identifier and credential locally. A public HTTPS domain is not inherently required to generate a text invitation, but a useful clickable HTTPS link and automatic invite-code lookup require a reachable resolver/domain or an equivalent rendezvous mechanism.

### Signaling constraint

WebRTC does not prescribe a signaling transport. Peers must exchange SDP offer/answer information and ICE candidates before a PeerConnection can be established. Trickle ICE may continue sending candidates after the initial offer/answer.

Therefore:
- a static invitation link alone must not be described as sufficient for every internet connection;
- a signaling path must carry the client's response and ICE candidates back to the host;
- signaling can be provided by an external managed WebSocket service, a self-hosted relay, or an out-of-band exchange;
- LAN discovery/direct connection may be an additional path, but must be tested separately;
- after direct ICE connectivity is established, game DataChannel traffic flows between host and client; TURN may relay that traffic only when direct connectivity fails;
- the signaling provider must not process game actions or authoritative game state.

The exact initial internet invitation UX remains an implementation question and must be validated on real Windows/Android devices and different NATs.

## 5. Signaling and infrastructure responsibilities

| Function | Owner / provider |
|---|---|
| Room creation and closure | Host application |
| Room identity and invite credential | Host application |
| Admission, seat assignment, player list | Host application |
| Authoritative game state | Host application |
| Invitation text/QR generation | Host application |
| SDP offer/answer and ICE exchange | Signaling path (hosted, self-hosted, or out-of-band) |
| NAT address discovery | STUN service, when needed |
| Traffic relay when direct ICE fails | TURN service, when needed |

A signaling service is a connection-bootstrap relay, not a room server. If it is unavailable, new internet connections may fail, but it must not invalidate the host's authority over an already established game. The exact behavior of an established DataChannel during signaling-service interruption must be tested.

## 6. Future invite-code-only joining

The future flow is:

1. Host creates a room locally and generates a short invite code plus a separate unpredictable join credential.
2. Client enters the code in Napoleon.
3. A rendezvous/signaling mechanism resolves the code to the currently active host signaling session and relays signaling messages.
4. The host application receives the join request and decides whether to admit the client and assign a seat.
5. The client establishes its DataChannel connection to the host.
6. The rendezvous service is not in the game-message path once direct host-client connectivity is established, unless TURN relay is required.

The invite code is a lookup key, not proof of authorization. Codes should expire when the room closes. Credentials should be short-lived, unpredictable, scoped to a room/join attempt, and revocable by the host.

## 7. Candidate connection-bootstrap options

### Option A: Managed signaling relay (first PoC candidate)

Metered Realtime provides managed WebSocket signaling with channels, presence, and direct messages. Its published documentation describes a raw JSON-over-WebSocket protocol, which makes a native C++ client possible without adopting its JavaScript SDK. This is a signaling candidate only; the Napoleon host remains the room authority.

Published limits require careful interpretation:
- Realtime Messaging free allowance: 100 peak concurrent connections and 100,000 messages/month; free tier is hard-capped.
- Current pricing page lists 500 MB/month TURN usage for the free tier and says no credit card is required.
- The Open Relay signaling page has also advertised 20 GB/month TURN, which conflicts with the current pricing page. Treat the lower 500 MB figure as the safe planning limit until the account dashboard and provider confirm the actual allowance.
- Do not enable paid overage or automatic recharge for the prototype.
- Provider availability, terms, quotas, and native-client protocol compatibility must be checked before production use.

References:
- https://www.metered.ca/tools/openrelay/webrtc-signaling-server/
- https://www.metered.ca/pricing
- https://www.metered.ca/realtime-messaging

### Option B: Self-operated signaling relay

A small WebSocket relay can forward room-scoped signaling messages without owning rooms or game state. However, it still needs a publicly reachable host, deployment, TLS, monitoring, abuse controls, and maintenance. “Self-hosted” does not mean “free to operate” unless an existing free hosting allowance is sufficient and its limits are acceptable.

### Option C: Cloudflare Durable Objects

Durable Objects can provide stateful WebSocket coordination and are available on a Workers Free plan. This is a candidate for a future minimal signaling/rendezvous relay, not a requirement for host-owned room management. The application would still need to implement signaling message routing, short-lived room lookup, authentication, and abuse controls. Free-plan limits and possible overages must be reviewed.

Reference: https://developers.cloudflare.com/durable-objects/

### Option D: Out-of-band signaling

For a controlled lab test, host and client can exchange offer/answer and ICE payloads through copy/paste or another messaging channel. This avoids a hosted signaling relay but is cumbersome and is not the intended consumer UX.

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

## 11. Open questions before implementation

1. Does Metered's raw WebSocket JSON protocol support the exact publish/subscribe/direct-message flow needed by libdatachannel native clients without its browser/Flutter/Python SDK?
2. Can a host behind common home/mobile NATs be reached with STUN-only ICE in target environments? Which cases require TURN?
3. Can Metered's free TURN quota be confirmed in the dashboard? The public signaling and pricing pages currently disagree (20 GB vs 500 MB).
4. Should the initial QR encode a complete invitation payload or a compact URI containing a short-lived reference? Measure payload size first.
5. Which Android minimum API and Windows activation mechanism are supported by the actual release builds?
6. Which domain, if any, will be used for verified HTTPS App Links in a later release?

## 12. Validation plan

- Windows host -> Android client on the same LAN.
- Android host -> Windows client on the same LAN.
- Both host directions across different internet connections.
- Invitation opened by link and by pasted text on both platforms.
- QR displayed on each host platform and read using a standard device camera/QR feature.
- Test signaling through Metered using raw WebSocket from a native C++ client; do not assume SDK interoperability.
- Verify invalid, expired, replayed, and revoked invitation handling.
- Verify four clients can join one host and clients never communicate directly.
- Record whether each test uses direct ICE, STUN, or TURN; do not claim universal connectivity from a single successful network.
