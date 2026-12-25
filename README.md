# Napoleon-Network-Lab

A standalone research and validation repository for evaluating networking options for NapoleonSolo. This repository is separate from the production Android and Windows applications.

## Goals

Implement Windows-hosted, host-authoritative multiplayer: the Windows app is the only host and up to four Windows/Android clients connect to it. Windows and Android are both supported as clients.

The product requirement is strict no-external-server operation: no hosted signaling, STUN, TURN, relay, room directory, matchmaking, or IP-reflection service. Users exchange per-client connection setup data directly (QR, text, or file). Cross-network reachability is not guaranteed without a usable direct network path.

## Canonical architecture document

The current product decisions, Windows-only host role, direct connection model, local network diagnostics, security requirements, implementation phases, and acceptance criteria are defined in [docs/INTERNET_MULTIPLAYER_DESIGN.md](docs/INTERNET_MULTIPLAYER_DESIGN.md). That document supersedes earlier invitation/signaling assumptions in historical research notes.

## Agreed network architecture

- Use a star topology: the host maintains one direct logical connection to each client.
- Clients communicate only with the host. Client-to-client connections and messaging are not part of the design.
- The host application is authoritative for the shared game state. It validates client actions, applies them through its game Core, and distributes the resulting information.
- Each application keeps its own game Core. The networking layer transports only the information needed by those Cores; it does not implement Napoleon rules, CPU strategy, or game progression.
- The Windows host maintains one PeerConnection for each connected client (up to four); each client maintains one connection to the host.
- Only the Windows application may host; Android is client-only.
- Send private information, such as a player's hand, only to the intended recipient.
- If the host disconnects or terminates, the current game ends. Host migration and mid-game recovery are out of scope for the initial version.
- Support one host and up to four clients (five players total).

## Candidate library

### libdatachannel (preferred proof-of-concept candidate)
- Repository: https://github.com/paullouisageneau/libdatachannel
- C++17 WebRTC Data Channels with Windows and Android support, ICE/STUN/TURN, and DTLS.
- The first experiment will validate libdatachannel alone; yojimbo is not planned for the initial proof of concept.
- The library does not provide Napoleon-specific room/player management or a hosted signaling/rendezvous service.
- Room lifecycle, seats, admission, and authoritative game state remain inside the Windows host application.
- The product configuration must not use external signaling, STUN, TURN, or relay services. Direct connectivity is limited by the users' IPv4/IPv6, NAT, and firewall configuration.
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
4. Build the Android client with the Android NDK/JNI and test Windows-host/Android-client interoperability. Android hosting is not supported.
5. Exercise a five-player session, including client disconnects and host termination.
6. Test internet connectivity across different networks using direct candidates only; record network combinations that cannot connect without external services.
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

The Windows-only host / Windows-and-Android client architecture and strict no-external-server requirement are defined in docs/INTERNET_MULTIPLAYER_DESIGN.md. The pinned libdatachannel proof of concept has passed a Windows-host/Android-client same-LAN DataChannel ping/pong test (2026-12-21). This validates transport interoperability in that direction and environment only. No library has been approved for production, and no Napoleon game messages or end-to-end multiplayer session have been validated.