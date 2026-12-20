# libdatachannel copy-paste SDP input fix

This patch targets the pinned libdatachannel revision:

- Repository: https://github.com/paullouisageneau/libdatachannel
- Commit: `af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc`

## Problem

The upstream copy-paste examples stopped reading a remote SDP at the first empty line. Pasting SDP with blank lines therefore submitted an incomplete description to `setRemoteDescription()`.

## Fix

Both Offerer and Answerer now read SDP until a line containing exactly `END_SDP`. Empty or whitespace-only lines are ignored, so they do not truncate the input or get passed to the SDP parser. If EOF occurs before the sentinel, the example reports an input error instead of submitting partial SDP.

## Apply

From the repository root:

```powershell
git -C .\third_party\libdatachannel apply .\patches\libdatachannel\0001-copy-paste-sdp-input.patch
```

The patch changes only the two copy-paste example source files. It does not include build output or local diagnostic backups.

## Use

When prompted for a remote description, paste the complete SDP, including any blank lines, then enter:

```
END_SDP
```

The separate remote-candidate menu remains unchanged.
