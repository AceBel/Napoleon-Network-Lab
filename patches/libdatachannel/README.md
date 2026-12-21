# libdatachannel copy-paste SDP input fix

This patch targets the pinned libdatachannel revision:

- Repository: https://github.com/paullouisageneau/libdatachannel
- Commit: `af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc`

## Problem

The upstream copy-paste examples stopped reading a remote SDP at the first empty line. Pasting SDP with blank lines therefore submitted an incomplete description to `setRemoteDescription()`.

## Fix

Both Offerer and Answerer read SDP until a line containing exactly `END_SDP`. Empty or whitespace-only lines are ignored. If EOF occurs before the sentinel or the SDP is empty, the example reports an input error rather than submitting a partial description.

## Apply from the parent repository root

The patch is based on clean upstream source files. If you want to discard local edits to these two example files and start clean, reset only those files first:

```powershell
git -C .\\third_party\\libdatachannel restore --source=HEAD -- examples/copy-paste/offerer.cpp examples/copy-paste/answerer.cpp
```

Then check and apply the patch:

```powershell
git -C .\\third_party\\libdatachannel apply --check ..\\..\\patches\\libdatachannel\\0001-copy-paste-sdp-input.patch
git -C .\\third_party\\libdatachannel apply ..\\..\\patches\\libdatachannel\\0001-copy-paste-sdp-input.patch
```

This resets or changes only the two source files named above. It does not remove build output, backups, or other local files.

## Use

When prompted for a remote description, paste the complete SDP, including any blank lines, then enter:

```
END_SDP
```

The separate remote-candidate menu remains unchanged.

## Automated local smoke test

For a repeatable Windows check, the repository also carries
`0002-add-local-smoke-test.patch`. It adds a small test executable to the pinned
libdatachannel copy-paste example directory. The executable creates two
`PeerConnection` instances in one process, automatically relays their SDP and
ICE candidates, then verifies a DataChannel ping/pong exchange. No clipboard,
manual candidate entry, STUN server, or second console window is required.

From the parent repository root, run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\run-local-webrtc-smoke-test.ps1
```

The runner verifies the pinned upstream commit before applying patches. It
applies the SDP input patch and smoke-test patch only when their changes are
not already present, configures the DataChannel-only build, builds the
`datachannel-local-smoke-test` target, and runs it. It does not reset or
overwrite local source files. A successful run exits with code 0 and prints
`LOCAL WEBRTC SMOKE TEST: PASS`; a timeout or connection error exits nonzero.

This test validates local PeerConnection/ICE/DataChannel mechanics in one
Windows process. It does not establish cross-network reachability, Android
interoperability, or multi-client behavior.
