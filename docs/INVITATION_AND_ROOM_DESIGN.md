# Invitation and Room-Joining Design (Superseded)

Status: historical design note; superseded on 2026-12-25.

The current authoritative design is [INTERNET_MULTIPLAYER_DESIGN.md](INTERNET_MULTIPLAYER_DESIGN.md).

The earlier draft allowed either Windows or Android to host and described optional later signaling/STUN/TURN services. Those assumptions are no longer current.

Current decisions:
- Windows is the only host/server platform.
- Windows and Android are client platforms.
- One Windows host supports up to four clients (five players total).
- The application uses no external signaling, STUN, TURN, relay, room directory, matchmaking, or IP-reflection service.
- Offer/Answer connection data is exchanged directly by QR, text, or file.
- Direct internet reachability is conditional on IPv6/IPv4 routing, NAT, and firewall configuration; universal connectivity is not promised.

See the canonical design document for the complete connection bootstrap, diagnostics, security, protocol, lifecycle, implementation phases, and acceptance criteria.
