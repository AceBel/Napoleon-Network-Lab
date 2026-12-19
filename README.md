# Napoleon-Network-Lab

A standalone research and validation repository for evaluating networking options for NapoleonSolo. This repository is separate from the production Android and Windows applications.

## Goals

Validate a host-authoritative multiplayer architecture: one player hosts the session and up to four other players connect as clients. The target is cross-platform play between Windows and Android without mandatory paid infrastructure.

Free external services may be considered, but connectivity must not be assumed to work through STUN alone in every network environment.

## Agreed network architecture

- Use a star topology: the host maintains one direct logical connection to each client.
- Clients communicate only with the host. Client-to-client connections and messaging are not part of the design.
- The host application is authoritative for the shared game state. It validates client actions, applies them through its game Core, and distributes the resulting information.
- Each application keeps its own game Core. The networking layer transports only the information needed by those Cores; it does not implement Napoleon rules, CPU strategy, or game progression.
- Send private information, such as a player's hand, only to the intended recipient.
- If the host disconnects or terminates, the current game ends. Host migration and mid-game recovery are out of scope for the initial version.
- Support one host and up to four clients (five players total).

## Candidate libraries

### libdatachannel
- Repository: https://github.com/paullouisageneau/libdatachannel
- Primary candidate for Windows and Android connectivity using WebRTC Data Channels, ICE/STUN, and encrypted transport.
- Provides the transport and connectivity mechanisms, but not Napoleon-specific room/player management, message schemas, authoritative game logic, or application-level recovery.
- TURN relay may be required for some network combinations; a free relay service is not guaranteed.

### yojimbo
- Repository: https://github.com/mas-bandwidth/yojimbo
- C++ client/server game-networking library; retained as a comparison candidate, not part of the initial implementation plan.
- Android build compatibility and the complete internet connectivity path require validation.
- Does not itself solve NAT traversal or provide a relay service.

No candidate is integrated or approved for production use at this stage. The current preferred direction is to validate libdatachannel alone before considering additional networking libraries.

## Responsibilities

### Networking layer
- Establish and close host-client connections.
- Exchange WebRTC signaling information through a separately provided signaling mechanism.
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
1. Build and run a minimal Windows-to-Windows host/client connection probe.
2. Validate one host with multiple independent client connections; confirm there is no client-to-client traffic.
3. Validate host-authoritative messaging and host-disconnect termination behavior.
4. Build the Android client with the Android NDK and test Windows-host/Android-client interoperability, then test the reverse host direction.
5. Exercise a five-player session (one host and four clients), including client disconnects and host termination.
6. Test internet connectivity across different networks, including ICE candidate exchange and cases where a TURN relay is needed.
7. Review transport security, authentication boundaries, private-state delivery, and malformed or out-of-order messages.
8. Record build steps, test environments, results, limitations, and licensing before choosing a production dependency.

## Production integration direction

Keep this experiment isolated until the approach is demonstrated to work on both Windows and Android. If adopted, production integration should respect the existing Android boundaries: `:game-protocol`, `:game-network`, and `:host-management`.

## Development policy
- Keep experiments and dependencies separate from the production game until validated.
- Prefer reproducible local builds and tests.
- Do not rely on paid GitHub Actions or other paid infrastructure for routine validation.
- Document external service dependencies and their cost/availability assumptions.
- Do not claim a connectivity test passed unless it has actually been run and its environment recorded.

## Status

Architecture direction agreed; implementation and end-to-end multiplayer validation are not yet complete. No networking library has been selected for production.