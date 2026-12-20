# Proof-of-Concept Validation Plan

Date: 2026-12-20
Status: Stage A Windows local-process transport test PASS (user-run 2026-12-20); Stage B Android device inspection PASS (user-run 2026-12-20); Android build and interoperability test pending.

## 1. Constraints and goals

The developer can use a Windows PC and an Android device, but cannot arrange a same-LAN multiplayer test. The inspected Android device is a Google Pixel 6a running Android 17 (API 37), primary ABI arm64-v8a, with supported ABIs arm64-v8a/armeabi-v7a/armeabi and 7.42 GB free on the reported /data filesystem.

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

Use the Windows PC as host and Android as client. Prefer a different-network arrangement if available (for example, PC broadband and Android mobile data), because this tests a more realistic path without requiring a shared LAN.

Build only the Android ABI actually supported by the device. Do not bundle emulator ABIs, debug symbols, media components, or unused architectures in the test APK. Use a minimal test screen and short text messages only.

Device inspection completed on 2026-12-20: Google Pixel 6a, Android 17 (API 37), primary ABI arm64-v8a, supported ABIs arm64-v8a/armeabi-v7a/armeabi, and 7.42 GB free. Build only arm64-v8a; do not include emulator or 32-bit ABIs.

Test:
- import offer by paste or file; QR is optional;
- generate and export answer by paste or file;
- apply answer on host;
- DataChannel open and bidirectional text exchange;
- app background/foreground and disconnect behavior.

If direct connection fails, capture the ICE gathering result and candidate types. A failure across different networks without STUN/TURN is an expected possible outcome, not automatically a libdatachannel defect.

### Stage C — Android host with Windows client

Repeat the same protocol with Android creating the offer and Windows creating the answer. This checks that the bootstrap format and adapter are platform-neutral in both directions.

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

1. Use libdatachannel v0.25.0, upstream commit `af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc`, as the PoC pin; retain its MPL-2.0 notices and review bundled dependency licenses.
2. Configure a DataChannel-only Release build (`NO_MEDIA=ON`, `NO_WEBSOCKET=ON`, `NO_TESTS=ON`). For Stage A, keep `NO_EXAMPLES=OFF` so the upstream copy/paste targets are available; build only those two targets. For Android, set `NO_EXAMPLES=ON`.
3. Build and run the one-command Windows local WebRTC smoke tests. First confirm automatic SDP/ICE relay and DataChannel ping/pong between two PeerConnections in one process; then confirm the same exchange between two independently launched processes using a local file-based signaling mailbox. The mailbox is test harness plumbing only, not a proposed production signaling design.
4. Connect the Android device over USB with USB debugging enabled and authorized, then run `scripts/inspect-android-device.ps1` to record its Android version, API level, supported ABI list, and available `/data` storage. **Completed 2026-12-20:** Google Pixel 6a, Android 17/API 37, arm64-v8a primary ABI, 7.42 GB free.
5. Confirm the installed Android NDK 27.2.12479018 and CMake 3.22.1 versions. Install the MSYS2 build prerequisites, then run `scripts/build-android-arm64.ps1` to build checksum-pinned OpenSSL 3.5.10 and libdatachannel for `arm64-v8a` with `NO_MEDIA=ON`, `NO_WEBSOCKET=ON`, `NO_TESTS=ON`, and `NO_EXAMPLES=ON`. See [ANDROID_NATIVE_BUILD.md](ANDROID_NATIVE_BUILD.md). This build recipe has been committed but has not yet been executed; record its result before proceeding to JNI.
6. Run the reverse host direction.
7. Expand to multiple clients only after the one-client path is stable.

## 6. Current limitations

No same-LAN test is available from the developer's environment. This plan deliberately does not make it a blocker. Windows local-process testing validates basic transport mechanics, including independent process boundaries, but it does not substitute for a same-LAN or cross-network test on separate devices.

A direct cross-network test may fail because the beta intentionally has no STUN/TURN service. Record the result and distinguish network reachability limitations from library/build defects.
