# AbViz Flow

A music player with 30 ways to draw a beat. Each hit bends the ink at the playhead, then travels left as the track plays.

[![Wash in Negative. White lines unfold into colored waves around the playhead.](docs/wash.webp)](https://github.com/johansimn/AbViz-Flow/raw/refs/heads/main/docs/wash.mp4)

**Wash** · Negative · [Watch with sound ↗](https://github.com/johansimn/AbViz-Flow/raw/refs/heads/main/docs/wash.mp4)

| Score · Paper | Flourish · Linen |
| :--- | :--- |
| [![Score leaves colorful marks behind the beat ruler](docs/score.webp)](https://github.com/johansimn/AbViz-Flow/raw/refs/heads/main/docs/score.mp4) | [![Flourish draws a single blue line across a linen background](docs/flourish.webp)](https://github.com/johansimn/AbViz-Flow/raw/refs/heads/main/docs/flourish.mp4) |
| [Watch Score with sound ↗](https://github.com/johansimn/AbViz-Flow/raw/refs/heads/main/docs/score.mp4) | [Watch Flourish with sound ↗](https://github.com/johansimn/AbViz-Flow/raw/refs/heads/main/docs/flourish.mp4) |

The previews loop silently. Select one for the 1080p, 60 fps MP4 with stereo audio. All three clips use the built-in track *Side A* and the Mac renderer. To record them again, run `bash mac/Tools/record.sh` with FFmpeg installed. The files land in `mac/build/gallery/`.

## The film

[![The AbViz Flow film: ink lines bend into colored waves at the playhead, above the words Every hit bends the ink](docs/film.jpg)](https://github.com/johansimn/AbViz-Flow/releases/download/film/AbVizFlow-landscape-4K60.mp4)

▶ **[Watch the film in 4K](https://github.com/johansimn/AbViz-Flow/releases/download/film/AbVizFlow-landscape-4K60.mp4)** (MP4, 3840 × 2160, 60 fps, 23 s, with sound, 162 MB) · **[Vertical version](https://github.com/johansimn/AbViz-Flow/releases/download/film/AbVizFlow-vertical-4K60.mp4)** (2160 × 3840, 163 MB)

Four of the 30 styles in 23 seconds: Wash, Voile, Swell and Veil. The app's own code draws the lines, printed finer here than the app exports them. The scenes and transitions were made for the film, so it isn't an export. It contains fast changes of light. The music is my own track, *Afterglow Signal*. Sound effects by Keeran Jagadesan (MIT).

## Preview frame rate

Under **Lines → Preview FPS**, choose **∞ Max** to use every available display refresh. The Mac player follows the screen the window is on. The browser follows its animation clock. Choose 120, 60 or 30 fps to limit rendering. AbViz remembers this setting, and the music keeps its original speed. Video export uses an independent frame rate.

## Start on Mac

Use Apple silicon with macOS 15 or newer, Xcode Command Line Tools and Python 3.

```sh
cd mac
bash build.sh
open "build/AbViz Flow.app"
```

Press Space to play the demo. Drop a local track or video into the player to analyze and export it. For other apps, open **Link music**.

| Source | What drives the display | Playback controls |
| --- | --- | --- |
| All Mac audio | Combined app output on an open-ended timeline | Use the source apps |
| Spotify or Apple Music | The selected player’s position and optional audio levels | Use AbViz or the player |
| Local media | The file and its measured beat grid | Seek, trim and export in AbViz |

**Now Playing** shows the active title and artist as tracks change. All Mac audio uses a compatible local metadata adapter or the optional [media-control](https://github.com/ungive/media-control) tool. A mix of several apps still has just one primary Now Playing title. If the source supplies no metadata, the lines keep moving. Spotify and Apple Music can also provide titles directly through their own modes.

All Mac audio is opt-in. It can include notifications and calls. Audio is analyzed on the Mac and never saved by this mode. **Stop listening** ends the session. Sound played on another device or restricted by the source may be unavailable. A missing Spotify or Music signal never switches the meter to system output.

See the [player guide](mac/README.md) for keyboard shortcuts, timing and export settings. The app is locally signed and has no Apple notarization.

## Start on iPhone

The iPhone app is built from the same sources as the Mac app, plus the files in `ios/`, so every style draws the same picture. It isn't on the App Store, so you build it on a Mac and sign it with your own Apple ID. A free Apple ID works.

You need Apple silicon, Xcode and an iPhone with iOS 18 or newer. Turn on **Settings → Privacy & Security → Developer Mode** on the iPhone.

1. Pick a bundle ID of your own, such as `com.yourname.abviz`. Apple gives each bundle ID to one team, so `studio.abviz.flow` won't work for you.
2. Get a signing profile from Xcode. Create a new iOS App project with that bundle ID. Under **Signing & Capabilities**, choose your team. Connect the iPhone and run the project once. Xcode saves the profile in `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`.
3. Build, sign and install AbViz from the repository root:

```sh
BUNDLE_ID=com.yourname.abviz bash ios/build.sh
profile=$(grep -l -a com.yourname.abviz ~/Library/Developer/Xcode/UserData/Provisioning\ Profiles/*)
security find-identity -v -p codesigning
bash ios/sign.sh "$profile" "<the Apple Development SHA-1 listed above>"
xcrun devicectl list devices
xcrun devicectl device install app --device <your iPhone's identifier> "ios/build/device/AbViz Flow.app"
```

If the iPhone reports an untrusted developer, trust your Apple ID under **Settings → General → VPN & Device Management**. With a free Apple ID, the app stops opening after 7 days. To fix that, repeat steps 2 and 3.

To try it without an iPhone, run `bash ios/build.sh simulator`, start the Simulator, then run `xcrun simctl install booted "ios/build/simulator/AbViz Flow.app"` and `xcrun simctl launch booted studio.abviz.flow`.

Turn the iPhone sideways for full screen. **Link music** offers these sources:

| Source | What drives the display | Playback controls |
| --- | --- | --- |
| Microphone | Any sound in the room, from any app or speaker | Use the source app |
| Spotify | Spotify's position on any device, plus optional microphone levels | Use AbViz (Spotify Premium) or Spotify |
| Apple Music | The Music app's position, plus optional microphone levels | Use AbViz or the Music app |
| Local media | A file from the Files app and its measured beat grid | Seek, trim and export in AbViz |

The microphone replaces All Mac audio, because iPhone apps can't hear other apps. It runs only while listening, and AbViz never saves live audio.

The Spotify app in `ios/Info.plist` is in development mode, so it only accepts accounts its owner has added. To use your own, create an app on [Spotify for Developers](https://developer.spotify.com/dashboard) with the redirect URI `abviz-flow://spotify-callback`, then build with `SPOTIFY_CLIENT_ID=<your client ID>`.

Exports use H.264, HEVC or ProRes and open the share sheet. These Mac features aren't on iPhone:
- FFmpeg-only codecs (VP9, AV1, FFV1)
- Browser pairing

## Browser

Run the local demo from the repository root.

```sh
python3 -m http.server 52818 --directory web --bind 127.0.0.1
```

Open [the local player](http://127.0.0.1:52818). Local playback works without a Mac companion. The browser reads common MP3 and MP4 title and artist tags on-device. Missing tags fall back to the filename. During local playback it shares the displayed title with system media controls where supported. For paired playback, the release app only accepts requests from the [private AbViz site](https://abviz-flow.genialcow15.chatgpt.site/). The browser sends a one-time code to the app, where the user confirms the source. The browser reads the title, artist, timing and numerical measurements over loopback. It cannot control the Mac player. Closing a tab leaves the native visualizer running.

Run `bash package.sh` from the repository root to rebuild the Mac download in `web/`. The downloadable ZIP is generated and excluded from source control.

## Tests

```sh
node tests/frames.cjs
node tests/ink.cjs
node tests/output.cjs
node tests/titles.cjs
bash mac/Tests/run.sh
bash mac/Tests/benchmark.sh
```

The web tests use built-in Node.js modules (Node 20 or newer). The Mac tests generate timing fixtures and exercise tap scope without starting live capture. The benchmark measures mesh preparation time. Display refresh rate and audio route latency depend on hardware.
