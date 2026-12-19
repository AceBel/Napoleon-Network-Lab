# Invitation and Room-Joining Design

Status: agreed product direction; transport details remain under investigation.
Date: 2026-12-20

## 1. Goals

Define one invitation flow that works across the Android and Windows editions, supports a host-owned room, avoids requiring an in-app QR scanner, and can evolve from connection-information invitations to invite-code-only joining.

This document defines the application-level direction. It does not claim that internet connectivity, NAT traversal, or signaling has already been solved.

## 2. Decisions

- A room is created and owned by the host application. The host application manages the room, seats, admission, and game session.
- A room supports one host and up to four clients (five players total).
- The network topology is a star: every client connects only to the host. There are no client-to-client connections.
- The initial release may share an invitation link or invitation text containing the bootstrap connection information.
- The same invitation content may be rendered as a QR code for display by the host. QR is only an encoding/presentation format; it is not a separate connection mechanism.
- Neither Android nor Windows needs an in-app QR scanner for the initial release.
- Android users may use the device's standard camera/QR feature to open or copy the invitation. Windows users may open a registered invitation URI or paste the invitation text into the app.
- The long-term target is joining by a short invite code alone. The code will resolve to the current room/host connection bootstrap through a rendezvous/signaling mechanism.
- The invitation and room-join model must be platform-neutral. Android and Windows must be able to host and join each other.
- No paid external service is mandatory. LAN and out-of-band invitation paths should remain possible. Internet connectivity without a rendezvous/signaling path is not assumed to work merely because an invite link exists.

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

Host migration and recovery of a game after host termination are out of scope for the initial version.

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

### Initial version

Support these user-facing paths:

1. **Open invitation link**: launch the installed Napoleon app when the platform has a handler registered, then show a confirmation screen before connecting.
2. **Paste invitation text**: user copies the invitation from chat/email and pastes it into the join screen. This is the dependable cross-platform fallback.
3. **Display invitation QR**: host displays a QR representation of the same invitation. The QR does not require an in-app scanner; the receiving device's system camera/QR feature can be used where available.

Do not make the Windows client depend on a camera. Do not make Android depend on a custom QR-scanning screen.

### Important signaling constraint

A WebRTC invitation is not necessarily a complete, one-way connection description. The peers normally need to exchange SDP offer/answer information and ICE candidates. With trickle ICE, candidate exchange can continue after the initial offer/answer.

Therefore:
- a static invitation link alone must not be described as sufficient for every internet connection;
- the signaling/rendezvous path must provide a way for the client's response and ICE candidates to reach the host;
- if no reachable signaling service is available, an out-of-band exchange (for example, copy/paste of a response payload) or a LAN-specific connection path may be needed;
- the exact initial internet invitation UX is an open implementation question and must be validated with real Windows/Android devices and different NATs.

The invitation format should be able to carry a bootstrap offer or reference without coupling the game protocol to WebRTC SDP.

## 5. Future invite-code-only joining

The future flow is:

1. Host creates a room and obtains a short invite code.
2. Client enters the code in Napoleon.
3. A rendezvous/signaling service resolves the code to the host's currently active room and brokers the signaling exchange.
4. The client establishes its DataChannel connection to the host.
5. The rendezvous service is not in the game-message path once the direct host-client connection is established, unless a TURN relay is needed for connectivity.

The invite code is a lookup key, not proof of authorization by itself. The join flow must also use a short-lived, unpredictable credential and host-side admission checks. Codes should expire when the room closes and should not be reused indefinitely.

## 6. Platform integration

### Android
- Receive invitation data through an Android deep link or pasted text.
- An HTTPS Android App Link requires a domain controlled by the project and a Digital Asset Links association file. Do not assume this is available until a domain is selected and configured.
- Use the operating system's camera/QR support rather than implementing an in-app scanner.

### Windows
- Support pasted invitation text regardless of URI registration.
- A URI protocol handler can provide one-click opening. The current unpackaged Windows desktop distribution must use a registration approach compatible with an unpackaged desktop app; packaged-only website URI handlers must not be assumed.
- Parse and validate invitation data in the application, not in shell command construction.

### Shared behavior
- Show room name/ID, host identity, platform, and any available expiry before joining.
- Require user confirmation before connecting.
- Reject malformed, expired, unsupported-version, or already-consumed invitations.
- Never execute commands or load arbitrary paths from invitation data.
- Avoid putting long-lived secrets in URLs, logs, analytics, or clipboard history where possible.

## 7. Security and privacy requirements

- Invitation credentials must be unpredictable, short-lived, and scoped to one room/join attempt.
- Host must authenticate/authorize each join and bind the accepted connection to a seat.
- Treat invitation text and QR contents as untrusted input.
- Validate payload size and version before parsing nested data.
- Do not expose private game state through room discovery or invitation metadata.
- Avoid logging SDP, ICE candidates, credentials, or complete invitation URLs in production logs.
- A copied or forwarded invitation may be usable by another person until expiry/revocation; host admission and seat limits remain authoritative.

## 8. Responsibilities and module boundaries

- Room lifecycle, seat management, and admission: host-management/application layer.
- Versioned invitation payload and game-message schemas: game-protocol (or a transport-independent protocol package).
- Invitation presentation and platform activation: Android/Windows UI adapters.
- SDP/ICE exchange and PeerConnection establishment: signaling/transport adapter.
- Data transport: libdatachannel candidate adapter.
- Napoleon rules, CPU decisions, and game progression: each app's Core; no game rules in the networking layer.

Keep the invitation payload independent of libdatachannel-specific types. A WebRTC bootstrap adapter may translate between generic invitation/session data and SDP/ICE.

## 9. Open questions before implementation

1. For the first internet-play prototype, which out-of-band signaling flow is acceptable if no rendezvous server is used (two-way copy/paste, a temporary signaling relay, or another mechanism)?
2. Can a host behind common home/mobile NATs be reached with STUN-only ICE in the target test environments? Which cases require TURN?
3. Should the initial QR encode the complete invitation payload or a compact URI containing an encoded payload/reference? Measure payload size before choosing.
4. Which Android minimum API and Windows activation mechanism are supported by the actual release builds?
5. Which domain, if any, will be used for verified HTTPS App Links in a later release?

## 10. Validation plan

- Windows host -> Android client on the same LAN.
- Android host -> Windows client on the same LAN.
- Both host directions across different internet connections.
- Invitation opened by link and by pasted text on both platforms.
- QR displayed on each host platform and read using a standard device camera/QR feature.
- Verify invalid, expired, replayed, and revoked invitation handling.
- Verify four clients can join one host and clients never communicate directly.
- Record whether each test uses direct ICE, STUN, or TURN; do not claim universal connectivity from a single successful network.
