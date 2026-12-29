# Car2TV — iOS (SwiftUI + CarPlay) Media Player & Template Scaffold

A clean, production-structured **iOS SwiftUI + official CarPlay** media player modeled after CarTV-style apps, complete with:

- **M3U / M3U8 IPTV Player**: Import from URL, paste raw playlist text, pick local `.m3u` / `.m3u8` files, or add single direct HLS/MP4 links. Parses `#EXTINF`, `tvg-id`, `tvg-name`, `tvg-logo`, `group-title`, `#EXTGRP`, and `#EXTVLCOPT` (`http-user-agent`, `http-referrer`). Includes public legal demo streams out of the box.
- **Categories, Search, Favorites & Resume Progress**: Shared across the iPhone app and CarPlay via an App Group container (`LibraryStore`).
- **Official CarPlay Template Integration**: `CPTemplateApplicationSceneDelegate` using dual entitlements (`com.apple.developer.carplay-video` + `com.apple.developer.carplay-audio`), `AVAudioSession` `.moviePlayback` mode for AirPlay video routing, `CPNowPlayingTemplate` + steering-wheel `MPRemoteCommandCenter` controls, and automatic audio-only fallback when video isn't permitted.
- **Web & Video Shortcuts**: Built-in shortcuts (YouTube, Twitch, Pluto TV, PBS Video, Vimeo) plus custom shortcuts in a car-friendly `WKWebView` browser with AirPlay HTML5 video support.
- **ReplayKit Screen Mirroring Extension**: `Car2TVBroadcastExtension` (`RPBroadcastSampleHandler`) with live App Group status/preview and optional HTTP JPEG upload to a LAN receiver endpoint.
- **Android Auto Template Scaffold**: Companion `android-auto-scaffold/` directory using `androidx.car.app.CarAppService` and `ListTemplate`.

---

## Does this work on CarPlay on iPhone?

Here is the honest breakdown as of **iOS 27.2+**:

| Feature | iPhone Screen | Standard CarPlay Car | CarPlay Video-in-Car Car (iOS 27+, Parked) |
| :--- | :---: | :---: | :---: |
| **M3U / HLS / MP4 Playback** | Yes | Audio-only + full browsing | Yes (via official AirPlay video) |
| **Favorites / Categories / Recents** | Yes | Yes | Yes |
| **Steering-Wheel / Now Playing Controls** | Yes | Yes | Yes |
| **Web Shortcuts (YouTube Browser)** | Yes (+ AirPlay to TV) | Not allowed by Apple | Not allowed by Apple |
| **Screen Mirroring (ReplayKit)** | Yes (to LAN receiver / AirPlay TV) | Not allowed by Apple | AirPlay video only (no unentitled mirroring) |

Apple patched the unofficial CarPlay browser/video workaround in **iOS 27.2** (October 2026). This project follows Apple's **official** CarPlay guidelines and never attempts to bypass OS restrictions.

---

## Requirements to Build & Run

Because this is a native iOS/CarPlay project, compiling and signing requires **macOS + Xcode**:

1. **macOS** with **Xcode 16+** (Xcode 27+ SDK recommended for native `CPPlaybackConfiguration` CarPlay video APIs).
2. **XcodeGen** (`brew install xcodegen`).
3. **Apple Developer Program** account with approved CarPlay entitlements from [developer.apple.com/carplay](https://developer.apple.com/carplay/):
   - `com.apple.developer.carplay-video` (iOS 27+ parked video browsing)
   - `com.apple.developer.carplay-audio` (allows app to appear on standard CarPlay cars as audio-only)
4. **Physical iPhone** for CarPlay entitlement testing (iOS Simulator ad-hoc signs builds and strips CarPlay entitlements; use Xcode's Device Hub / CarPlay Simulator to preview layouts).

### Quick Start (macOS)

```bash
cd Car2TV
xcodegen generate
open Car2TV.xcodeproj
```

Before building on a device:
1. Replace `com.example.car2tv.app`, `com.example.car2tv.app.BroadcastExtension`, and `group.com.example.car2tv` with your own Bundle IDs and App Group ID across:
   - `project.yml`
   - `Car2TV/Resources/Info.plist`
   - `Car2TV/Resources/Car2TV.entitlements`
   - `Car2TVBroadcastExtension/Car2TVBroadcastExtension.entitlements`
   - `Car2TVBroadcastExtension/SampleHandler.swift` (`appGroupID`)
2. Select your Apple Developer Team in Signing & Capabilities and attach your provisioning profile containing the approved CarPlay entitlements.
3. Optional (Xcode 27+ SDK): Uncomment the `CPPlaybackConfiguration` block in `Car2TV/CarPlay/CarPlaySceneDelegate.swift` to enable rich card-style video presentation badges.

### Building an Unsigned `.ipa` Without a Mac (GitHub Actions)

If you want to sideload with AltStore, SideStore, or Sideloadly without owning a Mac:
1. Push this `Car2TV/` folder to a GitHub repository.
2. Go to **Actions → Build Unsigned iOS IPA** and run the workflow.
3. Download the `Car2TV-unsigned-ipa` artifact and extract `Car2TV-unsigned.ipa`.
4. Install it with your sideloading tool.

> **Important sideloading limitation:** Free Apple ID sideloaders strip restricted entitlements such as `com.apple.developer.carplay-video` and `com.apple.developer.carplay-audio`. The iPhone app (M3U/HLS/MP4 playback, favorites, categories, web shortcuts, AirPlay to TVs) will work when sideloaded, **but it will not appear on CarPlay** unless signed with an Apple-approved CarPlay provisioning profile.

---

## Project Structure

```text
Car2TV/
├── project.yml                         # XcodeGen spec (App + Broadcast Extension + Tests)
├── Car2TV/
│   ├── App/Car2TVApp.swift             # SwiftUI entry + AppDelegate CarPlay scene routing
│   ├── Models/                         # Constants, Channel, Playlist, WebShortcut, MirrorState
│   ├── Services/                       # M3UParser, LibraryStore, MirrorStatusMonitor
│   ├── Playback/PlaybackController.swift # AVPlayer (.moviePlayback), AirPlay, Now Playing
│   ├── CarPlay/CarPlaySceneDelegate.swift # CPTabBarTemplate, dual video/audio fallback
│   ├── Views/                          # Channels, ImportSheet, Player, Shortcuts, Mirror, Settings
│   └── Resources/                      # Info.plist, Car2TV.entitlements, Assets.xcassets
├── Car2TVBroadcastExtension/           # ReplayKit Broadcast Upload Extension
├── Car2TVTests/M3UParserTests.swift    # Unit tests for M3U/M3U8 parser
└── android-auto-scaffold/              # Companion Android Auto CarAppService template
```

---

## Notes on HTTP Streams & Safety

- `Info.plist` enables `NSAllowsLocalNetworking` (for LAN receivers) without globally disabling App Transport Security. If you need to test legacy plain-`http://` external IPTV streams, review Apple's ATS exceptions carefully before shipping.
- Video playback is designed **strictly for parked viewing**. The app includes parked-mode confirmation prompts and automatically drops to audio-only when CarPlay withdraws video permission.
- Car2TV does **not** supply or host any TV channels or IPTV subscriptions.
