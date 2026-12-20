# Signaling and Free Infrastructure Research

Research date: 2026-12-20
Status: desk research; no service account, integration, or network test has been performed.

## 1. Beta decision: no mandatory external service

The beta target is private-group multiplayer using direct exchange of connection data between users. The beta must not require a hosted room manager, signaling relay, STUN service, or TURN relay.

The host application remains the sole owner of its room: it creates/closes the room, controls admission and seats, owns authoritative game state, and maintains up to four independent host-client PeerConnections.

A QR code, text payload, or file is only an out-of-band transfer format. It does not create network reachability by itself.

## 2. Direct two-way signaling exchange

WebRTC does not mandate a signaling transport. Peers must exchange SDP offer/answer and ICE candidate information, but this can be carried by QR, copy/paste, or file exchange.

Beta procedure:
1. Host creates an offer for one client PeerConnection.
2. Host waits for ICE gathering to complete and exports the offer plus candidates.
3. Client imports the offer, confirms host/room details, creates an answer, waits for ICE gathering to complete, and exports the answer plus candidates.
4. Host imports the answer and applies it to that client's PeerConnection.
5. Repeat independently for each client.

Start with non-trickle ICE so each direction exchanges one complete payload. This simplifies manual transfer but may increase setup time and payload size. Measure before committing to one QR per direction. Text/file export and import must be available if QR is too large.

Official background:
- https://webrtc.org/getting-started/peer-connections
- https://developer.mozilla.org/en-US/docs/Web/API/WebRTC_API/Signaling_and_video_calling

## 3. Important limitation: signaling is not NAT traversal

Direct QR/text/file exchange eliminates the need for a signaling server, but it does not provide STUN or TURN.

Without STUN, the application may only know local host candidates and other locally available addresses. Across separate home/mobile networks, direct connection may fail due to NAT or firewall restrictions. A usable global IPv6 path, router port forwarding, or another reachable network configuration may be needed. TURN is excluded from the strict no-service beta baseline.

Official references:
- https://webrtc.org/getting-started/peer-connections
- https://webrtc.org/getting-started/turn-server

Product requirements:
- Same-LAN play is a useful test case when available, but it is not a prerequisite for the current proof of concept.
- Cross-network direct connection is best-effort and must not be promised universally.
- No silent fallback to a third-party service or paid service.
- If feedback later shows that ordinary cross-network play is essential, propose optional managed signaling and STUN/TURN for a later release.

## 4. Later-release service candidates only

These are not beta dependencies.

### Metered Realtime
Potential managed WebSocket signaling provider. Raw WebSocket protocol may be usable from native C++, but quotas and TURN allowances must be rechecked before any later adoption.

### Cloudflare Durable Objects
Potential platform for a project-operated signaling/rendezvous relay. Requires implementation, deployment, authentication, rate limits, and maintenance. Does not provide TURN relay by itself.

### Self-operated WebSocket relay
Can forward signaling only, without owning the game room. Still requires public hosting, TLS, monitoring, abuse controls, and maintenance.

## 5. Recommendation

1. Freeze the beta requirement as no mandatory external service.
2. Define a provider-independent, versioned signaling payload.
3. Implement host offer export and answer import; client offer import and answer export.
4. Support QR display plus text/file fallbacks on both Windows and Android.
5. Test both host directions using the network arrangements available; same-LAN tests are optional.
6. Test cross-network cases separately and document NAT/firewall limitations.
7. Revisit managed signaling/STUN/TURN only after beta feedback.

## 6. Proof-of-concept checklist

- [ ] Versioned offer/answer envelope and validation.
- [ ] Nonce, expiry, room/session binding, and one-time use.
- [ ] Payload compression/encoding and size measurements.
- [ ] QR readability on phone and Windows displays.
- [ ] Text copy/paste and file import/export.
- [ ] Windows host/client local-process echo test on one PC.
- [ ] Windows host -> Android client, using the available network arrangement.
- [ ] Android host -> Windows client, using the available network arrangement.
- [ ] Optional same-LAN tests if a suitable environment becomes available.
- [ ] Two clients, then four clients, each with an independent host PeerConnection.
- [ ] No external signaling/STUN/TURN network requests in beta mode.
- [ ] Record cross-network outcomes by topology; do not infer universal connectivity.
