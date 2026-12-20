# Signaling and Free Infrastructure Research

Research date: 2026-12-20
Status: desk research; no account signup, service integration, or network test has been performed.

## 1. Scope and non-goal

Napoleon rooms are owned and managed by the host application. This research does not select or build a separate room-management server.

The only potential external role considered here is connection bootstrap:
- relay WebRTC SDP offer/answer and ICE candidate messages;
- optionally provide STUN/TURN configuration or TURN relay;
- optionally resolve a short invitation code to a currently active signaling session.

The external provider must not own room membership, player seats, admission decisions, game rules, or authoritative game state.

## 2. Candidate A: Metered Realtime

Official pages:
- Signaling: https://www.metered.ca/tools/openrelay/webrtc-signaling-server/
- Pricing: https://www.metered.ca/pricing
- Realtime Messaging: https://www.metered.ca/realtime-messaging

Published capabilities:
- Managed WebSocket signaling service.
- Channels, presence, and direct messages.
- SDP/ICE signaling is the stated WebRTC use case.
- Raw JSON-over-WebSocket protocol is documented at `wss://rms.metered.ca/v1?key=...`, so a native C++ client can potentially implement the protocol without the JavaScript SDK.
- Provider documentation says TURN credentials can be included in the welcome message.

Published free limits:
- Realtime Messaging: 100 peak concurrent connections and 100,000 messages/month.
- The pricing page currently lists 500 MB/month TURN usage on the free tier, $0/month, no credit card, and hard caps for free usage.
- The signaling page currently also advertises 20 GB/month free TURN. This conflicts with the pricing page. Use 500 MB as the conservative planning limit and confirm the actual account dashboard/terms before relying on TURN.
- Never enable paid overage or automatic recharge for the lab prototype.

Assessment:
- Best first managed-signaling candidate for a quick native WebSocket interoperability test.
- It is not a room server in the Napoleon architecture; use one opaque channel/session per host room and keep admission/seat decisions on the host.
- Do not embed a provider secret in the distributed app. Determine whether a publishable key can be restricted sufficiently, and whether scoped short-lived tokens can be minted without introducing a new backend.
- The raw protocol is documented, but compatibility with libdatachannel's C++ PeerConnection lifecycle and trickle ICE callbacks has not been tested.
- Free signaling quota appears generous for five-player hobby sessions, but TURN bandwidth is the likely constrained resource.

## 3. Candidate B: Cloudflare Durable Objects

Official pages:
- Overview: https://developers.cloudflare.com/durable-objects/
- Pricing: https://developers.cloudflare.com/durable-objects/platform/pricing/
- Limits: https://developers.cloudflare.com/durable-objects/platform/limits/

Published capabilities:
- Stateful serverless coordination for multiple clients.
- WebSocket support and WebSocket hibernation.
- SQLite-backed Durable Objects are available on the Workers Free plan.
- Free plan published limits include 100,000 requests/day and 13,000 GB-s/day; review the current pricing and limits pages before deployment.

Assessment:
- Strong candidate if the project later wants to own the signaling protocol and invitation-code resolver.
- Requires writing and maintaining the WebSocket signaling relay, authentication, expiration, rate limits, abuse protection, and deployment.
- Does not itself provide TURN relay. A separate STUN/TURN path is still needed.
- It should store only ephemeral room lookup/session routing data, not become the authoritative owner of the Napoleon room.

## 4. Candidate C: Out-of-band signaling

For a lab-only test, host and client can exchange SDP and ICE payloads manually through copy/paste or an existing messenger.

Advantages:
- No signaling service account or hosted relay required.
- Useful to isolate and debug libdatachannel PeerConnection behavior.

Disadvantages:
- Poor user experience.
- Trickle ICE can generate multiple candidate updates, making manual exchange cumbersome.
- Not suitable as the intended public multiplayer invitation flow.

## 5. Candidate D: Self-operated WebSocket relay

A small WebSocket relay can forward signaling messages without owning game rooms. However, it still requires a publicly reachable host, TLS, deployment, monitoring, abuse controls, and maintenance. Hosting on the Windows host's own machine is not a general internet solution because inbound reachability and NAT/firewall configuration cannot be assumed.

This is not the first choice unless a genuinely free, reliable hosting allowance is identified and validated.

## 6. Recommendation

1. Keep room creation, lifecycle, player list, admission, seats, and game state inside the host app.
2. For the first internet signaling proof of concept, test Metered Realtime raw WebSocket with a native C++ client.
3. Test direct ICE first. Test TURN only where direct connectivity fails.
4. Keep the signaling interface provider-neutral so Metered can be replaced with Cloudflare Durable Objects or a self-operated relay later.
5. Do not require an external service for same-LAN testing.
6. Do not claim free end-to-end service until actual account quotas, terms, connection behavior, and Windows/Android interoperability are verified.

## 7. Required proof-of-concept tests

- Connect two native C++ WebSocket clients to Metered Realtime.
- Subscribe and exchange a room-scoped message with correlation IDs.
- Implement host-side signaling session and one client.
- Exchange SDP offer/answer and trickle ICE candidates through the service.
- Establish a libdatachannel DataChannel and send a small reliable ordered message.
- Verify host-side admission and seat binding independently of provider presence.
- Add Android NDK/JNI client and test both host directions.
- Test service interruption before and after PeerConnection establishment.
- Confirm TURN quota and whether TURN credentials are usable by libdatachannel.
- Test quota exhaustion behavior; ensure no paid overage can occur.
