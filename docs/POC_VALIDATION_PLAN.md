# Proof-of-Concept Validation Plan

> Current-scope note (2026-12-25): the product architecture now permits Windows hosting only. The historical Stage C reverse-host test (Android host -> Windows client) is obsolete and must not be treated as a required validation task. See [INTERNET_MULTIPLAYER_DESIGN.md](INTERNET_MULTIPLAYER_DESIGN.md).

Date: 2026-12-21
Status: Stage A Windows local-process transport test PASS (user-run 2026-12-20); Stage B Windows-host/Android-client same-LAN transport test PASS (user-run 2026-12-21); Stage C reverse host direction NOT TESTED; cross-network reachability NOT TESTED.

## 1. Constraints and goals

The available test environment includes a Windows 11 PC and a Google Pixel 6a running Android 17 (API 37), primary ABI arm64-v8a, with supported ABIs arm64-v8a/armeabi-v7a/armeabi and 7.42 GB free on the reported /data filesystem. A same-LAN test is now available and has passed; a separate-network test has not been performed.

The proof of concept must therefore:
- avoid making a same-LAN test a prerequisite or acceptance gate;
- keep Android installation size, CPU use, memory use, and test data small;
- validate the transport separately from the full Napoleon game;
- never report a test as passed unless it was actually executed and its environment recorded.

The beta product requirement remains no mandatory external signaling, STUN, or TURN service. This constraint is independent of the validation plan.

## 2. Test stages

### Stage A — Windows-only local transport test

**Result: PASS (user-run on Windows, 2026-12-20).** The in-process and independently launched host/client tests completed automatic SDP/ICE exchange and bidirectional DataChannel ping/pong. The independent-process run used a temporary local file mailbox for signaling. This does not establish connectivity between separate devices or networks.

First reuse the upstream v0.25.0 copy/paste example rather than writing a new transport sample. Source files: `examples/copy-paste/offerer.cpp`, `examples/copy-paste/answerer.cpp`, and `examples/copy-paste/README.md`. These examples already implement two independent console peers and manual out-of-band exchange without a signaling server. Preserve their MPL-2.0 notices if copied or modified.

Build the library and only the two copy/paste targets from the pinned checkout. The repository includes `scripts/build-windows-poc.ps1`, which clones the pinned tag if needed, verifies the exact commit, configures the lean build, and builds only these two targets. Run it from PowerShell:

```powershell
cmake -S . -B build-poc -DNO_MEDIA=ON -DNO_WEBSOCKET=ON -DNO_TESTS=ON -DNO_EXAMPLES=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build build-poc --config Release --target datachannel-copy-paste-offerer datachannel-copy-paste-answerer
```

The upstream example exchanges the SDP description and ICE candidates as separate manual steps (trickle-style); this is only a library smoke test. It does not yet validate the planned single complete offer/answer envelope for the beta.

Run two independent Windows processes on the same PC:
- Process H creates a host PeerConnection and DataChannel.
- Process C creates a client PeerConnection and DataChannel.
- Exchange complete offer/answer payloads through local files or clipboard.
- Confirm ICE connection, DataChannel open, bidirectional text messages, ordered delivery, and clean close.

This is a local-process test, not a same-LAN test. It validates basic SDP/ICE and DataChannel integration without requiring a second device or external service.

Record:
- pinned libdatachannel revision and build configuration;
- Windows version, compiler, architecture;
- offer/answer payload sizes and ICE gathering duration;
- candidate types and selected candidate pair;
- connection time, message results, and teardown result.

### Stage B — Windows host with Android client

**Result: PASS (user-run on 2026-12-21).** Windows 11 PC acted as host and a Google Pixel 6a running Android 17/API 37 (arm64-v8a) acted as client on the same LAN. No external signaling service, STUN, or TURN service was enabled.

The Android app connected to the Windows host over TCP signaling on port 39000. The peers exchanged the SDP Offer/Answer and ICE candidates, established the WebRTC PeerConnection and DataChannel, then completed the bidirectional ping/pong exchange. Evidence:
- Windows: `[SIGNAL] Answer applied.`, `[WebRTC] connected`, `[DATA] DataChannel open. Sending ping.`, `[DATA] Received: pong-from-client`, and `PASS: Windows-Android LAN DataChannel exchange completed.`
- Android: `DataChannel opened`, `DataChannel message received: bytes=14 text=ping-from-host`, `pong-from-client sent successfully`, and `LAN smoke test finishing: success=true result=PASS: Windows-Android LAN DataChannel exchange completed.`

This is a same-LAN transport test only. It does not validate a different-network path, the reverse host direction, game-protocol messages, multiple clients, or production reliability. The standalone pinned Android OpenSSL/libdatachannel cross-build recipe remains a separate NOT TESTED item; the Android test APK build and device installation did succeed.

The device inspection completed on 2026-12-20: Google Pixel 6a, Android 17/API 37, primary ABI arm64-v8a, supported ABIs arm64-v8a/armeabi-v7a/armeabi, and 7.42 GB free. Keep the test APK limited to arm64-v8a; do not include emulator or 32-bit ABIs.

If a future direct connection across different networks fails, capture ICE gathering results and candidate types. Without STUN/TURN, such a failure is an expected possible outcome, not automatically a libdatachannel defect.

### Stage C — Android host with Windows client (obsolete)

**Out of current product scope as of 2026-12-25.** Android is client-only; do not implement or run reverse-host validation as an acceptance requirement. Validate Windows host -> Android client instead.

### Stage D — Multiple clients

Only after one-client tests pass, add independent client connections:
- one host plus two clients;
- then one host plus four clients;
- verify that each client has a separate PeerConnection and no client-to-client traffic exists.

### Stage E — Cross-network limitations

Record direct-connection outcomes across available network combinations. Because beta excludes external STUN/TURN, do not promise connectivity through arbitrary NATs or firewalls. A usable globally reachable address, IPv6 path, or manual router configuration may be required.

Do not add external services or silently enable STUN/TURN to make a test pass. Any such experiment requires a separately agreed scope.

## 3. Android footprint controls

- Use a dedicated minimal test app; do not install or modify the production game for transport experiments.
- Build only the device's verified ABI.
- Disable media and unused optional components in libdatachannel.
- Keep test payloads and logs text-only and bounded.
- Avoid retaining multiple APK copies on the device.
- Measure the final APK size, installed size, peak memory, CPU use, and connection setup time rather than estimating them.
- Provide a clear uninstall/cleanup step after testing.

Approximately 8 GB free storage is not, by itself, a reason to defer Android testing. Actual package and runtime footprint must still be measured.

## 4. Test evidence format

For every run, record:
- date and test ID;
- host and client platform/version;
- network type on each endpoint (same PC, same LAN, separate networks, mobile data, etc.);
- whether any external service was enabled;
- libdatachannel revision and build options;
- offer/answer byte counts and ICE candidate types;
- connection state transitions and selected candidate pair where available;
- message send/receive results;
- failure reason or logs with credentials, SDP, and ICE addresses redacted.

Use three result states: PASS, FAIL, and NOT TESTED. Do not treat NOT TESTED as PASS.

## 5. Immediate next actions

1. **Next: Stage C — Android host with Windows client.** Reverse the roles and validate Offer/Answer, ICE, DataChannel establishment, and bidirectional ping/pong. Keep the same no-external-service constraint.
2. Run the standalone pinned Android OpenSSL/libdatachannel cross-build recipe in [ANDROID_NATIVE_BUILD.md](ANDROID_NATIVE_BUILD.md) and record its result. This recipe has not yet been executed; do not confuse it with the Android test APK build/install, which succeeded for the LAN test.
3. After both host directions pass, define and validate the versioned application-message envelope independently of the transport. Keep game rules and progression in the game Core; the network layer must not implement Napoleon rules.
4. Expand to multiple clients only after the one-client path is stable, then test one host plus four clients and verify no client-to-client messaging.

## 6. Current limitations

The Windows-host/Android-client same-LAN transport path has passed once. The reverse host direction, separate-network connectivity, multi-client topology, standalone Android cross-build recipe, game-protocol messages, authentication, private-state routing, and end-to-end Napoleon gameplay remain NOT TESTED.

A direct cross-network test may fail because the beta intentionally has no STUN/TURN service. Record the result and distinguish network reachability limitations from library/build defects.
