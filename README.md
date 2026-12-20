# OfflineFirst

A two-screen SwiftUI visit log for iPhone. Built with Codex. See [the plan](PLAN.md) for four persistence options and the tradeoffs behind the choice.

[Watch the simulator demo](demo.mp4) · A scripted sample logs a visit offline and shows it syncing when the stub reconnects.

## Run

From the repository root on macOS with full Xcode selected and an iOS 17+ iPhone simulator installed, run `./run.sh`. It uses a booted iPhone or boots the first available one. If no standalone Simulator window opens, open OfflineFirst.xcodeproj in Xcode, select that iPhone and press Run. No packages or account required.

## Check the offline flow

1. Open the cloud menu and enable **Simulate offline**. This switch controls the local stub independently of actual network connectivity.
2. Tap **Log visit**, enter a shop, choose an outcome, optionally enter a note and save. Look for **Pending sync**.
3. Quit and relaunch. The visit and offline setting should remain. Disable the switch and watch for **Synced**.
4. The list shows the current local day. The pending count and retry loop include older records.

App/Log.swift writes Application Support/visits.json before the form closes. The foreground loop retries every five seconds, on activation and when visits or connectivity settings change. The stub writes a receipt per UUID under Application Support/stub. Replaying after an interrupted acknowledgment replaces the same receipt. Synced means locally acknowledged only. Uninstalling deletes both copies.

## Tests

Run on macOS 14+ with Xcode installed.

```sh
mkdir -p .build && swiftc App/Log.swift App/VisitAPI.swift Tests.swift -o .build/tests && .build/tests
```

Tests cover pending data after restart, HTTP request encoding, response handling, idempotent and overlapping retries, saving during delivery, photo persistence and protection against overwriting unreadable data. Verified with Xcode 27.2 and launched on an iPhone 18 Pro simulator running iOS 27.2.

## Next change

See the [server sync TODO](TODO.md). The app currently builds `PUT https://offlinefirst.invalid/v1/visits/{uuid}` requests and handles them entirely on the device. For larger histories, move synchronous snapshot writes off the main actor into a transactional SQLite store.

## Shop-front photo

Use **Add photo** in the form to choose one image from Photos. You can replace or remove it before saving. For offline use, pick a photo already on your phone. Take new pictures with the system Camera app first. The app resizes the image to at most 1024 pixels on its longest side and stores a JPEG with the visit and its stub receipt. Existing visits without photos remain readable. For a large photo history, store files separately to avoid rewriting every image on each sync.
