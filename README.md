# Napoleon-Network-Lab

A standalone research and validation repository for evaluating networking options for NapoleonSolo. This repository is separate from the production Android and Windows applications.

## Goals

Validate a host-authoritative multiplayer architecture: one player hosts the session and up to four other players connect as clients. The target is cross-platform play between Windows and Android without mandatory paid infrastructure.

Free external services may be considered, but connectivity must not be assumed to work through STUN alone in every network environment.

## Candidate libraries

### libdatachannel
- Repository: https://github.com/paullouisageneau/libdatachannel
- C++ WebRTC implementation; candidate for Windows and Android connectivity using ICE/STUN and encrypted transport.
- Does not provide game-specific lobby, player/session management, or game-state synchronization.
- TURN relay may be required for some network combinations; a free relay service is not guaranteed.

### yojimbo
- Repository: https://github.com/mas-bandwidth/yojimbo
- C++ client/server game-networking library; candidate for reliable game-message transport.
- Android build compatibility and the complete internet connectivity path require validation.
- Does not itself solve NAT traversal or provide a relay service.

No candidate is integrated or approved for production use at this stage.

## Validation plan
1. Build and run a minimal Windows-to-Windows connection probe.
2. Validate host-authoritative messaging and disconnect/reconnect behavior.
3. Build the Android client with the Android NDK and test Windows-to-Android interoperability.
4. Test internet connectivity across different networks, including ICE candidate exchange and cases where a TURN relay is needed.
5. Exercise a five-player session (one host and four clients), including late joins, disconnects, and host termination.
6. Review transport security, authentication boundaries, and malformed or out-of-order messages.
7. Record build steps, test environments, results, limitations, and licensing before choosing a production dependency.

## Architecture direction

One player acts as the authoritative host/server. Other players connect to that host. The host validates actions and distributes resulting game state; clients must not be trusted to decide outcomes authoritatively.

Keep this experiment isolated until the approach is demonstrated to work on both Windows and Android. If adopted, production integration should respect the existing Android boundaries: `:game-protocol`, `:game-network`, and `:host-management`.

## Development policy
- Keep experiments and dependencies separate from the production game until validated.
- Prefer reproducible local builds and tests.
- Do not rely on paid GitHub Actions or other paid infrastructure for routine validation.
- Document external service dependencies and their cost/availability assumptions.
- Do not claim a connectivity test passed unless it has actually been run and its environment recorded.

## Status

Research and planning only. No networking library has been selected for production, and no end-to-end multiplayer prototype has been validated.