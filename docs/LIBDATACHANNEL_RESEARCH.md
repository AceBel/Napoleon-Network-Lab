# libdatachannel Research

> Architecture note (2026-12-25): this is historical library research. The current product design permits Windows hosting only and Windows/Android clients; Android hosting and any external signaling/STUN/TURN/relay service are out of scope. See [INTERNET_MULTIPLAYER_DESIGN.md](INTERNET_MULTIPLAYER_DESIGN.md) for the current requirements.

Research date: 2026-12-20
Status: desk research; no build or runtime test has been performed in this repository.

## Executive assessment

`libdatachannel` is a strong candidate for Napoleon's shared Windows/Android transport layer. It provides WebRTC Data Channels and the underlying ICE, STUN/TURN, DTLS, and SCTP mechanisms. It is C++17, has a C API, supports Windows and Android, and is licensed under MPL-2.0.

Official sources:
- Project: https://github.com/paullouisageneau/libdatachannel
- Build instructions: https://github.com/paullouisageneau/libdatachannel/blob/master/BUILDING.md
- C API reference: https://libdatachannel.org/pages/reference.html
- License: https://github.com/paullouisageneau/libdatachannel/blob/master/LICENSE
- Android NDK CMake guidance: https://developer.android.com/ndk/guides/cmake

## Fit with the agreed Napoleon architecture

- Topology: one host and up to four clients (five players total).
- Each client connects only to the host. No client-to-client connection or message routing is required.
- The host application is authoritative for shared game state.
- Each platform keeps its own game Core. The transport adapter moves application messages but does not implement game rules, CPU decisions, or turn progression.
- A host-side PeerConnection is required for each connected client; the host therefore manages up to four PeerConnections. Each client manages one PeerConnection to the host.
- Host termination ends the current game in the initial version. Host migration is out of scope.

## What the library provides

- WebRTC PeerConnection and DataChannel APIs.
- Reliable, ordered DataChannel mode by default; reliability and ordering can also be configured.
- DTLS-protected data transport.
- ICE connectivity checks, STUN, TURN, and trickle ICE.
- C++ API and C API.
- Optional WebSocket implementation.
- CMake targets `LibDataChannel::LibDataChannel` and `LibDataChannel::LibDataChannelStatic`.

Because Napoleon's messages are small and correctness matters more than minimum latency, start with the default reliable, ordered DataChannel mode. Do not introduce unordered or partially reliable channels until measurements demonstrate a need.

## What the application must still implement

1. Room creation, room codes/invites, player identity, seat assignment, and admission rules.
2. Signaling transport and rendezvous: deliver SDP offer/answer and ICE candidates between the host and the intended client.
3. Authentication/authorization of joining players and binding a signaling identity to a game seat.
4. Napoleon message schema, serialization, protocol versioning, and validation.
5. Host-side action validation and authoritative Core execution.
6. Per-client filtering of private information, especially hands and other hidden state.
7. Game-level event IDs, duplicate-action protection, state snapshot/resynchronization, and reconnect policy.
8. Host shutdown notification and game termination behavior.

Important distinction: the library includes WebSocket APIs, but it does not provide a hosted signaling/rendezvous service or a room directory. WebRTC peers must exchange SDP and ICE candidate information over an application-chosen signaling path. A host-hosted signaling socket is not automatically reachable through NAT; internet matchmaking/signaling reachability must be designed and tested separately.

## Build and integration findings

- The project uses CMake and documents Windows/MSVC builds, including prebuilt Windows packages for x64, x86, and ARM64.
- The project README lists Android as a supported platform.
- Android NDK builds use the NDK CMake toolchain and an ABI-specific build, for example `arm64-v8a`; Android's official documentation recommends the NDK toolchain file for command-line CMake builds.
- The project supports a reduced Data-Channel-only build with `NO_MEDIA`. WebSocket support can separately be disabled with `NO_WEBSOCKET` if signaling is implemented elsewhere.
- **PoC dependency pin: libdatachannel v0.25.0, upstream commit `af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc`** (release published 2026-11-29). Use this exact commit for reproducible experiments; do not track `master`. This is a PoC pin, not production approval.
- The exact Android NDK build recipe, minimum API level, ABI set, and dependency configuration still need to be proven in our own build. The device ABI must be queried before choosing the single ABI to build.

Recommended integration shape:
- Keep a small C++ transport adapter as the only code that directly depends on libdatachannel.
- Reuse that adapter's core implementation on Windows and Android.
- On Android, expose a narrow JNI boundary to Kotlin; do not expose libdatachannel classes to Kotlin or to the game Core.
- Keep game messages and game rules independent of the transport library.

## Licensing

Upstream has used MPL-2.0 since version 0.18. It is not a whole-application copyleft license: using the unmodified library as a dependency does not require licensing the entire game under MPL. If MPL-covered source files are modified and distributed, the corresponding modified covered files have source-disclosure obligations under MPL. Include the license and required notices in distributed builds, and review the licenses of bundled dependencies separately.

## Risks and open questions

- Signaling/rendezvous is the largest architecture gap. A no-paid-service goal does not remove the need for a reachable signaling path for internet play.
- STUN-only connectivity will not work in every NAT/firewall combination; TURN fallback may be required. A self-hosted TURN service still has hosting and bandwidth costs.
- Android support is claimed upstream, but our exact NDK/toolchain/ABI combination has not yet been built or tested.
- JNI lifecycle, native callback threading, object lifetime, app backgrounding, network changes, and clean shutdown need explicit handling.
- Reliable ordered delivery applies to a DataChannel connection; it does not replace game-level event IDs, authorization, snapshots, or recovery logic.
- The host's four independent PeerConnections and five-player load must be tested on real devices and varied networks.

## Recommended validation sequence

1. Pin a specific upstream release/commit and record its dependency revisions and license notices.
2. Build a minimal Windows x64 DataChannel echo pair using two processes, with no Napoleon code.
3. Add the agreed host-star topology: one host process with two client processes, then scale to four clients.
4. Add a minimal Android NDK/JNI client, building only the device's verified ABI. Same-LAN testing is not a prerequisite because it is not available in the developer's environment.
5. Test Windows-host/Android-client and Android-host/Windows-client using direct offer/answer exchange. Prefer separate networks where available and record candidate types and failure conditions.
6. Keep the beta configuration free of external signaling, STUN, and TURN. Treat cross-network failures caused by NAT/firewall reachability as a documented limitation, not automatically as a library defect.
7. Test disconnects, host termination, app background/foreground transitions, network changes, malformed messages, and repeated/old game events.
8. Only after those tests, define the production adapter API and integrate it with the existing app boundaries.

Upstream's `examples/copy-paste/` offerer/answerer pair is the first Windows smoke-test baseline; it already performs manual out-of-band SDP/candidate exchange without a signaling server. Its separate candidate exchange is a transport smoke test, not the final beta's single-envelope bootstrap format.

See [POC_VALIDATION_PLAN.md](POC_VALIDATION_PLAN.md) for the staged test procedure and Android footprint controls.

## Decision at this stage

Proceed with a libdatachannel-only proof of concept pinned to v0.25.0 (`af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc`). For the DataChannel-only experiment, use `NO_MEDIA=ON`, `NO_WEBSOCKET=ON`, and `NO_TESTS=ON`. Keep `NO_EXAMPLES=OFF` for the initial Windows smoke test so the upstream copy/paste offerer/answerer targets are built; build only those targets. Use `NO_EXAMPLES=ON` for the minimal Android build. Do not add yojimbo. This is a reproducible PoC dependency pin, not production dependency approval.