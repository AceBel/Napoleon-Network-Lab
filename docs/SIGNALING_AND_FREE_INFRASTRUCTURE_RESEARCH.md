# Signaling and Infrastructure Research (Historical)

Status: historical research note; superseded on 2026-12-25.

The current product decision is **strict no-external-server operation**. The application must not use hosted signaling, STUN, TURN, a relay, room directory, matchmaking service, or an IP-reflection service.

The current authoritative design is [INTERNET_MULTIPLAYER_DESIGN.md](INTERNET_MULTIPLAYER_DESIGN.md). It specifies:
- Windows-only host; Windows/Android clients.
- Per-client SDP Offer/Answer exchange through user-mediated QR, text, or file transfer.
- Local-only network diagnostics in the Windows host.
- Direct IPv6 or suitably configured IPv4 connectivity where available.
- Explicit limitations for NAT, CGNAT, port forwarding, and firewalls.
- No silent fallback to external services.

Provider names and service-enabled options mentioned in the earlier research are not approved for implementation under the current scope. Any change to the no-external-server requirement requires a separate explicit product decision.
