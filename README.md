# Napoleon-Network-Lab

A standalone research and validation repository for evaluating networking options for NapoleonSolo. This repository is separate from the production Android and Windows applications.

## Goals

Validate a host-authoritative multiplayer architecture: one player hosts the session and up to four other players connect as clients. The target is cross-platform play between Windows and Android without mandatory paid infrastructure.

The beta must not depend on external signaling, STUN, or TURN services. Users exchange connection setup data directly (QR, text, or file). Cross-network reachability is not guaranteed without a usable direct network path.

## Agreed network architecture

- Use a star topology: the host maintains one direct logical connection to each client.
- Clients communicate only with the host. Client-to-client connections and messaging are not part of the design.
- The host application is authoritative for the shared game state. It validates client actions, applies them through its game Core, and distributes the resulting information.
- Each application keeps its own game Core. The networking layer transports only the information needed by those Cores; it does not implement Napoleon rules, CPU strategy, or game progression.
- A host-side PeerConnection is maintained for each connected client; the host manages up to four connections and each client manages one.
- Send private information, such as a player's hand, only to the intended recipient.
- If the host disconnects or terminates, the current game ends. Host migration and mid-game recovery are out of scope for the initial version.
- Support one host and up to four clients (five players total).

## Candidate library

### libdatachannel (preferred proof-of-concept candidate)
- Repository: https://github.com/paullouisageneau/libdatachannel
- C++17 WebRTC Data Channels with Windows and Android support, ICE/STUN/TURN, and DTLS.
- The first experiment will validate libdatachannel alone; yojimbo is not planned for the initial proof of concept.
- The library does not provide Napoleon-specific room/player management or a hosted signaling/rendezvous service.
- Room lifecycle, seats, admission, and authoritative game state remain inside the host application. An external service, if used, only relays connection bootstrap/signaling and optionally TURN traffic.
- TURN relay may be required for some network combinations; free quotas are limited and must be verified before relying on them.
- Detailed findings: [docs/LIBDATACHANNEL_RESEARCH.md](docs/LIBDATACHANNEL_RESEARCH.md).
- Invitation and host-owned room design: [docs/INVITATION_AND_ROOM_DESIGN.md](docs/INVITATION_AND_ROOM_DESIGN.md).
- Signaling-only infrastructure candidates: [docs/SIGNALING_AND_FREE_INFRASTRUCTURE_RESEARCH.md](docs/SIGNALING_AND_FREE_INFRASTRUCTURE_RESEARCH.md).

## Responsibilities

### Networking layer
- Establish and close host-client connections.
- Import and export WebRTC offer/answer payloads through direct QR, text, or file exchange; no hosted signaling service is required for the beta.
- Send and receive application messages.
- Expose connection status and transport errors to the application.
- Keep transport details independent of the game Core.

### Application and game Core
- Define and serialize the game messages exchanged between clients and host.
- Manage rooms, seats, player identity, and admission.
- Validate player actions and maintain the authoritative game state on the host.
- Deliver each client only the public and private state it is allowed to see.
- Handle game-level event identifiers, duplicate actions, and state synchronization.

## Validation plan
1. Pin an upstream release/commit and record dependency revisions and license notices.
2. Build a minimal Windows x64 DataChannel echo pair using two processes.
3. Validate one host with multiple independent client connections; confirm there is no client-to-client traffic.
4. Build the Android client with the Android NDK/JNI and test Windows-host/Android-client interoperability, then test the reverse host direction.
5. Exercise a five-player session, including client disconnects and host termination.
6. Test internet connectivity across different networks, including ICE candidate exchange and cases where a TURN relay is needed.
7. Review authentication, private-state delivery, malformed messages, duplicate actions, and event ordering.
8. Record build steps, test environments, results, limitations, and licensing before production integration.

## Proof-of-concept execution plan

The validation sequence started with two Windows processes on one PC and then moved to a minimal Android test app using only the device's verified ABI. On 2026-12-21, a Windows host and the Pixel 6a Android client completed a same-LAN TCP-signaling and WebRTC DataChannel ping/pong test. This validates that one host direction on the tested LAN only; reverse host direction and cross-network reachability remain untested. Same-LAN testing is not a prerequisite for future validation. See [docs/POC_VALIDATION_PLAN.md](docs/POC_VALIDATION_PLAN.md). The pinned Windows build is prepared by [scripts/build-windows-poc.ps1](scripts/build-windows-poc.ps1). Before choosing the Android NDK ABI, inspect the connected device with the read-only [scripts/inspect-android-device.ps1](scripts/inspect-android-device.ps1) script. The one-command local transport check is [scripts/run-local-webrtc-smoke-test.ps1](scripts/run-local-webrtc-smoke-test.ps1); it verifies DataChannel ping/pong first between two in-process PeerConnections and then between two independently launched Windows processes. The second test exchanges SDP and ICE candidates through a temporary local file mailbox; this is test-only signaling plumbing, not a production signaling dependency.

## Production integration direction

Keep this experiment isolated until the approach is demonstrated to work on both Windows and Android. If adopted, production integration should respect the existing Android boundaries: `:game-protocol`, `:game-network`, and `:host-management`.

## Development policy
- Keep experiments and dependencies separate from the production game until validated.
- Prefer reproducible local builds and tests.
- Do not rely on paid GitHub Actions or other paid infrastructure for routine validation.
- Document external service dependencies and their cost/availability assumptions.
- Do not claim a connectivity test passed unless it has actually been run and its environment recorded.

## Status

Architecture direction agreed. The pinned libdatachannel proof of concept has passed a Windows-host/Android-client same-LAN DataChannel ping/pong test (2026-12-21). This validates transport interoperability in that direction and environment only. No library has been approved for production, and no Napoleon game messages or end-to-end multiplayer session have been validated.