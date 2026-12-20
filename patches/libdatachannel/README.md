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
